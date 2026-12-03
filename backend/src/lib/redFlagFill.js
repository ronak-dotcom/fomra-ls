// Background red-flag check of every lead (lead_red_flags).
//
// pg_cron calls POST /api/poi/red-flags/fill-next every couple of minutes
// with the same Vault secret as the infrastructure fill. Each call claims the
// next lead with GPS and no check (or an old / incomplete one) via
// red_flag_claim(), checks the map around its pin and saves the answer. A
// database trigger on lead_red_flags tells management about a new red flag.

const { parseLeadGps } = require('./leadGps');
const { supabase, retryAfterMinutes, START_BUDGET_MS } = require('./infraScoreFill');

const UNREADABLE_GPS_RETRY_MIN = 7 * 24 * 60;

/** The lead's survey numbers, as the red-flag check takes them. */
function surveysOf(job) {
  const out = [];
  if (String(job.survey_number || '').trim()) {
    out.push({ survey: String(job.survey_number), sub: String(job.sub_division || '') });
  }
  for (const s of Array.isArray(job.additional_survey_numbers) ? job.additional_survey_numbers : []) {
    if (s && String(s.survey_number || '').trim()) {
      out.push({ survey: String(s.survey_number), sub: String(s.sub_division || '') });
    }
  }
  return out.slice(0, 10);
}

/**
 * Runs checks until the time budget is used. [fetchRedFlags] is
 * (lat, lon) => payload (see redFlags.js).
 */
async function fillNextRedFlags({ secret, fetchRedFlags, db = supabase(), now = () => Date.now() }) {
  if (!secret) {
    const err = new Error('not allowed');
    err.status = 401;
    throw err;
  }
  const started = now();
  const filled = [];
  const failed = [];
  let idle = false;

  while (now() - started < START_BUDGET_MS) {
    const jobs = await db('rpc/red_flag_claim', {
      method: 'POST',
      body: { p_secret: secret, p_limit: 1 },
    });
    const job = Array.isArray(jobs) ? jobs[0] : null;
    if (!job) {
      idle = true;
      break;
    }
    const where = `lead_id=eq.${encodeURIComponent(job.lead_id)}`;

    const reportFailure = async (message, retryMin) => {
      const at = new Date(now());
      await db('lead_red_flag_attempts?on_conflict=lead_id', {
        method: 'POST',
        prefer: 'resolution=merge-duplicates,return=minimal',
        body: {
          lead_id: job.lead_id,
          failures: (job.failures || 0) + 1,
          last_error: String(message).slice(0, 500),
          last_attempt_at: at.toISOString(),
          next_try_at: new Date(at.getTime() + retryMin * 60000).toISOString(),
        },
      });
      failed.push({ leadId: job.lead_id, error: String(message).slice(0, 200) });
    };

    const pin = parseLeadGps(job.gps);
    if (!pin) {
      await reportFailure('GPS not readable', UNREADABLE_GPS_RETRY_MIN);
      continue;
    }

    let payload;
    try {
      payload = await fetchRedFlags(pin.lat, pin.lon, surveysOf(job));
    } catch (e) {
      await reportFailure(e.message || e, retryAfterMinutes((job.failures || 0) + 1));
      // The map servers are busy; leave the rest for the next call.
      break;
    }

    await db('lead_red_flags?on_conflict=lead_id', {
      method: 'POST',
      prefer: 'resolution=merge-duplicates,return=minimal',
      body: {
        lead_id: job.lead_id,
        lat: pin.lat,
        lon: pin.lon,
        payload,
        checked_at: new Date(now()).toISOString(),
      },
    });
    await db(`lead_red_flag_attempts?${where}`, {
      method: 'DELETE',
      prefer: 'return=minimal',
    });
    filled.push({ leadId: job.lead_id, complete: payload.complete === true });
  }

  return { filled, failed, idle };
}

module.exports = { fillNextRedFlags, surveysOf };
