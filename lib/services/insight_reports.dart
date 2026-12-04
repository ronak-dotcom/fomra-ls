import 'package:intl/intl.dart';

import '../analytics/monthly_target_progress.dart';
import '../analytics/team_performance.dart';
import '../models/land_lead.dart';
import '../models/land_lead_meeting.dart';
import '../models/land_lead_site_visit.dart';
import '../models/lead_review.dart';
import '../models/monthly_target_submission.dart';
import '../utils/lead_rate.dart';
import 'report_catalog_service.dart';
import 'stage_history_service.dart';

/// What the follow-up and management reports read, besides the leads.
class InsightInputs {
  final DateTime now;

  /// Latest approved review per lead.
  final Map<String, LeadReview> latestReviews;

  /// Every review logged (approved or waiting for approval).
  final List<LeadReview> reviews;
  final LeadStageTimeline timeline;
  final List<LandLeadMeeting> meetings;
  final List<LandLeadSiteVisit> siteVisits;

  /// Monthly target submissions for the month the report looks at.
  final List<MonthlyTargetSubmission> targets;

  InsightInputs({
    DateTime? now,
    this.latestReviews = const {},
    this.reviews = const [],
    LeadStageTimeline? timeline,
    this.meetings = const [],
    this.siteVisits = const [],
    this.targets = const [],
  })  : now = now ?? DateTime.now(),
        timeline = timeline ?? LeadStageTimeline(const []);
}

/// Follow-ups due, Stuck leads, Activity vs target, Land bank value,
/// Conversion & speed, Weekly summary and Review discipline.
abstract final class InsightReports {
  static final _d = DateFormat('dd MMM yyyy');
  static final _short = DateFormat('d MMM');

  static String _exec(LandLead l) =>
      l.createdByName.trim().isEmpty ? '—' : l.createdByName.trim();
  static String _key(String s) => s.trim().toLowerCase();
  static String _pct(int part, int whole) =>
      whole == 0 ? '—' : '${(part / whole * 100).round()}%';
  static String _acres(double a) => a.toStringAsFixed(1);
  static String _money(double? v) => v == null || v <= 0 ? '—' : formatRupees(v);

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
  static int _daysSince(DateTime d, DateTime now) =>
      _day(now).difference(_day(d.toLocal())).inDays;

  /// Live = still being worked: not signed, not dropped.
  static List<LandLead> _live(List<LandLead> leads) =>
      [for (final l in leads) if (!l.status.isTerminal) l];

  static List<MapEntry<String, List<LandLead>>> _byExec(List<LandLead> leads) {
    final map = <String, List<LandLead>>{};
    for (final l in leads) {
      (map[_exec(l)] ??= []).add(l);
    }
    return map.entries.toList()
      ..sort((a, b) {
        final c = b.value.length.compareTo(a.value.length);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
  }

  // ── Follow-ups due ───────────────────────────────────────────────────────

  static ReportPreviewData followUps(List<LandLead> leads, InsightInputs i) {
    final now = i.now;
    final today = _day(now);
    final weekEnd =
        today.subtract(Duration(days: today.weekday - 1)).add(const Duration(days: 7));
    final live = _live(leads);
    LeadReview? latest(LandLead l) => i.latestReviews[l.leadId];

    final overdue = <LandLead>[];
    final dueWeek = <LandLead>[];
    final never = <LandLead>[];
    final noDate = <LandLead>[];
    for (final l in live) {
      final r = latest(l);
      final next = r?.nextReviewDate;
      if (r == null) {
        never.add(l);
      } else if (next == null) {
        noDate.add(l);
      } else if (next.isBefore(today)) {
        overdue.add(l);
      } else if (next.isBefore(weekEnd)) {
        dueWeek.add(l);
      }
    }
    int late(LandLead l) => today.difference(latest(l)!.nextReviewDate!).inDays;
    overdue.sort((a, b) => late(b).compareTo(late(a)));
    dueWeek.sort((a, b) =>
        latest(a)!.nextReviewDate!.compareTo(latest(b)!.nextReviewDate!));
    never.sort((a, b) => a.addedOn.compareTo(b.addedOn));

    final execs = _byExec(live);
    List<LandLead> mine(List<LandLead> set, String exec) =>
        [for (final l in set) if (_exec(l) == exec) l];

    return ReportPreviewData(
      generatedAt: now,
      summary: [
        (label: 'Overdue', value: '${overdue.length}'),
        (label: 'Due this week', value: '${dueWeek.length}'),
        (label: 'Never reviewed', value: '${never.length}'),
      ],
      sections: [
        ReportPreviewSection(
          title: 'By executive',
          headers: const [
            'Executive',
            'Live leads',
            'Overdue',
            'Due this week',
            'Never reviewed',
            'No next date',
            'Most days late',
          ],
          rows: [
            for (final e in execs)
              [
                e.key,
                '${e.value.length}',
                '${mine(overdue, e.key).length}',
                '${mine(dueWeek, e.key).length}',
                '${mine(never, e.key).length}',
                '${mine(noDate, e.key).length}',
                () {
                  final o = mine(overdue, e.key);
                  return o.isEmpty ? '—' : '${late(o.first)}';
                }(),
              ],
          ],
          rowLeads: [
            for (final e in execs) [...mine(overdue, e.key), ...mine(never, e.key)],
          ],
          screenColumns: const [0, 2, 3, 4],
          emptyMessage: 'No live leads.',
        ),
        ReportPreviewSection(
          title: 'Overdue reviews',
          headers: const [
            'Lead ID',
            'Lead',
            'Executive',
            'Stage',
            'Last review',
            'Next review was',
            'Days late',
          ],
          rows: [
            for (final l in overdue)
              [
                l.leadId,
                l.displayName,
                _exec(l),
                l.status.shortLabel,
                _d.format(latest(l)!.reviewedAt.toLocal()),
                _d.format(latest(l)!.nextReviewDate!),
                '${late(l)}',
              ],
          ],
          rowLeads: [for (final l in overdue) [l]],
          screenColumns: const [0, 1, 2, 6],
          emptyMessage: 'No overdue reviews.',
        ),
        ReportPreviewSection(
          title: 'Due this week',
          headers: const ['Lead ID', 'Lead', 'Executive', 'Stage', 'Due'],
          rows: [
            for (final l in dueWeek)
              [
                l.leadId,
                l.displayName,
                _exec(l),
                l.status.shortLabel,
                _short.format(latest(l)!.nextReviewDate!),
              ],
          ],
          rowLeads: [for (final l in dueWeek) [l]],
          screenColumns: const [0, 1, 2, 4],
          emptyMessage: 'Nothing due this week.',
        ),
        ReportPreviewSection(
          title: 'Never reviewed',
          headers: const ['Lead ID', 'Lead', 'Executive', 'Stage', 'Added', 'Days old'],
          rows: [
            for (final l in never)
              [
                l.leadId,
                l.displayName,
                _exec(l),
                l.status.shortLabel,
                _d.format(l.addedOn.toLocal()),
                '${_daysSince(l.addedOn, now)}',
              ],
          ],
          rowLeads: [for (final l in never) [l]],
          screenColumns: const [0, 1, 2, 5],
          emptyMessage: 'Every live lead has been reviewed.',
        ),
        ReportPreviewSection(
          title: 'Reviewed, but no next date',
          headers: const ['Lead ID', 'Lead', 'Executive', 'Last review'],
          rows: [
            for (final l in noDate)
              [
                l.leadId,
                l.displayName,
                _exec(l),
                _d.format(latest(l)!.reviewedAt.toLocal()),
              ],
          ],
          rowLeads: [for (final l in noDate) [l]],
          fileOnly: noDate.isEmpty,
          emptyMessage: 'None.',
        ),
      ],
    );
  }

  // ── Stuck leads ──────────────────────────────────────────────────────────

  static const _ageBands = [(0, 15), (16, 30), (31, 60), (61, 1 << 30)];
  static const _ageBandLabels = ['0–15 days', '16–30', '31–60', '60+'];

  static ReportPreviewData stuck(List<LandLead> leads, InsightInputs i) {
    final now = i.now;
    final live = _live(leads);
    final days = {
      for (final l in live)
        l.leadId: _daysSince(i.timeline.enteredCurrentStage(l), now),
    };
    final since = {
      for (final l in live) l.leadId: i.timeline.enteredCurrentStage(l),
    };
    int d(LandLead l) => days[l.leadId]!;
    final sorted = [...live]..sort((a, b) => d(b).compareTo(d(a)));
    final stages = [
      for (final s in [...funnelStages, LeadStatus.onHold])
        (s, [for (final l in live) if (l.status == s) l]),
    ].where((e) => e.$2.isNotEmpty).toList();
    List<LandLead> band(List<LandLead> set, int b) => [
          for (final l in set)
            if (d(l) >= _ageBands[b].$1 && d(l) <= _ageBands[b].$2) l,
        ];
    String avg(List<LandLead> set) => set.isEmpty
        ? '—'
        : (set.fold<int>(0, (s, l) => s + d(l)) / set.length).round().toString();
    final over30 = [for (final l in live) if (d(l) > 30) l];
    final execs = _byExec(live);

    return ReportPreviewData(
      generatedAt: now,
      summary: [
        (label: 'Live leads', value: '${live.length}'),
        (label: 'Same stage 30+ days', value: '${over30.length}'),
        (label: 'Longest (days)', value: sorted.isEmpty ? '—' : '${d(sorted.first)}'),
      ],
      sections: [
        ReportPreviewSection(
          title: 'Days in the current stage',
          headers: ['Stage', 'Leads', ..._ageBandLabels, 'Average days'],
          rows: [
            for (final (s, set) in stages)
              [
                s.shortLabel,
                '${set.length}',
                for (var b = 0; b < _ageBands.length; b++) '${band(set, b).length}',
                avg(set),
              ],
          ],
          rowLeads: [for (final (_, set) in stages) set],
          screenColumns: const [0, 2, 3, 4, 5],
          emptyMessage: 'No live leads.',
        ),
        ReportPreviewSection(
          title: 'Longest in their stage',
          headers: const [
            'Lead ID',
            'Lead',
            'Executive',
            'Stage',
            'In stage since',
            'Days',
            'Village',
          ],
          rows: [
            for (final l in sorted)
              [
                l.leadId,
                l.displayName,
                _exec(l),
                l.status.shortLabel,
                _d.format(since[l.leadId]!.toLocal()),
                '${d(l)}',
                l.village.trim().isEmpty ? '—' : l.village.trim(),
              ],
          ],
          rowLeads: [for (final l in sorted) [l]],
          screenColumns: const [0, 1, 3, 5],
          emptyMessage: 'No live leads.',
        ),
        ReportPreviewSection(
          title: 'By executive',
          headers: const ['Executive', 'Live leads', '30+ days', '60+ days', 'Average days'],
          rows: [
            for (final e in execs)
              [
                e.key,
                '${e.value.length}',
                '${e.value.where((l) => d(l) > 30).length}',
                '${e.value.where((l) => d(l) > 60).length}',
                avg(e.value),
              ],
          ],
          rowLeads: [
            for (final e in execs) [for (final l in e.value) if (d(l) > 30) l],
          ],
          emptyMessage: 'No live leads.',
        ),
      ],
    );
  }

  // ── Activity vs target ───────────────────────────────────────────────────

  /// The month a period covers, when it is exactly one calendar month.
  static DateTime? monthOf(ReportPeriod p) =>
      p.kind == ReportPeriodKind.month || p.kind == ReportPeriodKind.lastMonth
          ? p.start
          : null;

  static ReportPreviewData activity(
    List<LandLead> leads,
    ReportPeriod period,
    InsightInputs i,
  ) {
    final ids = {for (final l in leads) l.leadId};
    final byId = {for (final l in leads) l.leadId: l};
    final firsts = FirstMeetings.of(i.meetings.where((m) => ids.contains(m.leadId)));
    final month = monthOf(period);
    final periodKey =
        month == null ? null : MonthlyTargetSubmission.periodOf(month.year, month.month);

    final names = <String, String>{};
    void addName(String n) {
      final k = _key(n);
      if (k.isEmpty || k == 'management') return;
      names.putIfAbsent(k, () => n.trim());
    }

    for (final l in leads) {
      addName(l.createdByName);
    }
    final targets = <String, Map<String, int>>{};
    for (final t in i.targets) {
      if (!t.isApproved || t.period != periodKey) continue;
      if (names.containsKey(_key(t.employeeName))) {
        targets[_key(t.employeeName)] = t.effectiveValues;
      }
    }

    final added = <String, List<LandLead>>{};
    for (final l in leads) {
      if (period.contains(l.addedOn)) (added[_key(l.createdByName)] ??= []).add(l);
    }
    Map<String, List<LandLeadMeeting>> meetingsBy(List<LandLeadMeeting> list) {
      final m = <String, List<LandLeadMeeting>>{};
      for (final x in list) {
        if (period.contains(x.metAt)) (m[_key(x.loggedByName)] ??= []).add(x);
      }
      return m;
    }

    final self = meetingsBy(firsts.self);
    final mgmt = meetingsBy(firsts.management);
    final reviews = <String, int>{};
    for (final r in i.reviews) {
      if (r.isRejected || !ids.contains(r.leadId) || !period.contains(r.reviewedAt)) {
        continue;
      }
      reviews[_key(r.reviewedBy)] = (reviews[_key(r.reviewedBy)] ?? 0) + 1;
    }
    final forward = <String, List<LandLead>>{};
    for (final l in leads) {
      for (final c in i.timeline.of(l.leadId)) {
        if (period.contains(c.at) &&
            funnelRank(c.from) >= 0 &&
            funnelRank(c.to) > funnelRank(c.from)) {
          (forward[_key(l.createdByName)] ??= []).add(l);
          break;
        }
      }
    }

    String vs(int done, String category, String k) {
      final t = targets[k]?[category] ?? 0;
      return t > 0 ? '$done / $t' : '$done';
    }

    // Overall productivity for a one-month period: the same rows as Home's
    // Team performance, counted to now (this month) or the month's end.
    final productivity = <String, TargetProductivity>{};
    if (month != null) {
      final monthEnd = DateTime(month.year, month.month + 1)
          .subtract(const Duration(milliseconds: 1));
      for (final r in TeamPerformanceRow.build(
        leads: leads,
        meetings: [
          for (final m in i.meetings)
            if (ids.contains(m.leadId)) m,
        ],
        targets: i.targets,
        now: i.now.isBefore(monthEnd) ? i.now : monthEnd,
      )) {
        productivity[_key(r.executive)] = r.productivity;
      }
    }
    final team = TargetProductivity.team([
      for (final k in names.keys)
        if (productivity[k] case final p?) p,
    ]);

    final keys = names.keys.toList()
      ..sort((a, b) => (added[b]?.length ?? 0).compareTo(added[a]?.length ?? 0));
    int total(Map<String, List<Object>> m) =>
        m.values.fold(0, (s, v) => s + v.length);

    final meetingRows = [
      for (final m in [...firsts.self, ...firsts.management])
        if (period.contains(m.metAt) && byId.containsKey(m.leadId)) m,
    ]..sort((a, b) => b.metAt.compareTo(a.metAt));

    return ReportPreviewData(
      generatedAt: i.now,
      summary: [
        (label: 'New leads', value: '${total(added)}'),
        (label: 'Owner meetings', value: '${total(self)}'),
        (label: 'Mgmt meetings', value: '${total(mgmt)}'),
      ],
      sections: [
        ReportPreviewSection(
          title: month == null
              ? 'By executive'
              : 'By executive · done / target for ${DateFormat('MMMM').format(month)}'
                  '${team.hasTarget ? ' · team productivity ${team.label}' : ''}',
          headers: [
            'Executive',
            if (month != null) 'Productivity',
            'New leads',
            'Owner meetings',
            'Mgmt meetings',
            'Reviews logged',
            'Moved a stage forward',
          ],
          rows: [
            for (final k in keys)
              [
                names[k]!,
                if (month != null) productivity[k]?.label ?? '—',
                vs(added[k]?.length ?? 0, TargetCategory.siteVisits.key, k),
                vs(self[k]?.length ?? 0, TargetCategory.selfMeetings.key, k),
                vs(mgmt[k]?.length ?? 0, TargetCategory.managementMeetings.key, k),
                '${reviews[k] ?? 0}',
                '${forward[k]?.length ?? 0}',
              ],
          ],
          rowLeads: [for (final k in keys) added[k] ?? const []],
          // With a target month the on-screen table swaps Reviews logged
          // for Productivity; the download keeps every column.
          screenColumns: const [0, 1, 2, 3, 4],
          emptyMessage: 'No activity in this period.',
        ),
        ReportPreviewSection(
          title: 'Meetings in this period',
          headers: const ['Date', 'Lead ID', 'Lead', 'Logged by', 'Management present'],
          rows: [
            for (final m in meetingRows)
              [
                _d.format(m.metAt.toLocal()),
                m.leadId,
                byId[m.leadId]!.displayName,
                m.loggedByName.trim().isEmpty ? '—' : m.loggedByName.trim(),
                m.managementPresent ? 'Yes' : 'No',
              ],
          ],
          rowLeads: [for (final m in meetingRows) [byId[m.leadId]!]],
          screenColumns: const [0, 2, 3, 4],
          emptyMessage: 'No first meetings in this period.',
        ),
      ],
    );
  }

  // ── Land bank value ──────────────────────────────────────────────────────

  static ReportPreviewData landBank(List<LandLead> leads, InsightInputs i) {
    final live = _live(leads);
    final signed = [for (final l in leads) if (l.status == LeadStatus.signed) l];
    final rates = {for (final l in [...live, ...signed]) l.leadId: LeadRate.of(l)};
    LeadRate r(LandLead l) => rates[l.leadId]!;
    double acres(Iterable<LandLead> set) =>
        set.fold(0.0, (s, l) => s + r(l).acres);
    double value(Iterable<LandLead> set) =>
        set.fold(0.0, (s, l) => s + (r(l).total ?? 0));
    String avgRate(Iterable<LandLead> set) {
      final priced = [for (final l in set) if (r(l).total != null && r(l).acres > 0) l];
      final a = acres(priced);
      return a <= 0 ? '—' : formatRupees(value(priced) / a);
    }

    bool missing(LandLead l) => r(l).isRated && r(l).perAcre == null;
    final stages = [
      for (final s in [...funnelStages.where((s) => s != LeadStatus.signed), LeadStatus.onHold])
        (s.shortLabel, [for (final l in live) if (l.status == s) l]),
      ('Signed', signed),
    ].where((e) => e.$2.isNotEmpty).toList();
    final execs = _byExec(live);
    final villages = <String, List<LandLead>>{};
    for (final l in live) {
      final v = l.village.trim().isEmpty ? '—' : l.village.trim();
      (villages[v] ??= []).add(l);
    }
    final villageRows = villages.entries.toList()
      ..sort((a, b) => value(b.value).compareTo(value(a.value)));
    String low(List<LandLead> set) {
      final v = [for (final l in set) if (r(l).perAcre != null) r(l).perAcre!]..sort();
      return v.isEmpty ? '—' : formatRupees(v.first);
    }

    String high(List<LandLead> set) {
      final v = [for (final l in set) if (r(l).perAcre != null) r(l).perAcre!]..sort();
      return v.isEmpty ? '—' : formatRupees(v.last);
    }

    final noRate = [for (final l in live) if (missing(l)) l];
    final byValue = [...live]
      ..sort((a, b) => (r(b).total ?? 0).compareTo(r(a).total ?? 0));

    return ReportPreviewData(
      generatedAt: i.now,
      summary: [
        (label: 'Live acres', value: _acres(acres(live))),
        (label: 'Live value', value: '≈ ${_money(value(live))}'),
        (label: 'Avg rate / acre', value: avgRate(live)),
      ],
      sections: [
        ReportPreviewSection(
          title: 'By stage',
          headers: const ['Stage', 'Leads', 'Acres', 'Value', 'Avg rate / acre', 'No rate yet'],
          rows: [
            for (final (label, set) in stages)
              [
                label,
                '${set.length}',
                _acres(acres(set)),
                _money(value(set)),
                avgRate(set),
                '${set.where(missing).length}',
              ],
          ],
          rowLeads: [for (final (_, set) in stages) set],
          screenColumns: const [0, 1, 2, 3, 4],
          emptyMessage: 'No live leads.',
        ),
        ReportPreviewSection(
          title: 'By executive',
          headers: const ['Executive', 'Leads', 'Acres', 'Value', 'Avg rate / acre'],
          rows: [
            for (final e in execs)
              [e.key, '${e.value.length}', _acres(acres(e.value)), _money(value(e.value)), avgRate(e.value)],
          ],
          rowLeads: [for (final e in execs) e.value],
          emptyMessage: 'No live leads.',
        ),
        ReportPreviewSection(
          title: 'By village',
          headers: const ['Village', 'Leads', 'Acres', 'Value', 'Lowest rate', 'Average rate', 'Highest rate'],
          rows: [
            for (final e in villageRows)
              [e.key, '${e.value.length}', _acres(acres(e.value)), _money(value(e.value)), low(e.value), avgRate(e.value), high(e.value)],
          ],
          rowLeads: [for (final e in villageRows) e.value],
          screenColumns: const [0, 1, 2, 3, 5],
          emptyMessage: 'No live leads.',
        ),
        ReportPreviewSection(
          title: 'Live leads without a rate',
          headers: const ['Lead ID', 'Lead', 'Executive', 'Stage', 'Rate as typed'],
          rows: [
            for (final l in noRate)
              [l.leadId, l.displayName, _exec(l), l.status.shortLabel, r(l).typed.isEmpty ? 'Not given' : r(l).typed],
          ],
          rowLeads: [for (final l in noRate) [l]],
          screenColumns: const [0, 1, 2, 4],
          emptyMessage: 'Every live lead has a rate.',
        ),
        ReportPreviewSection(
          title: 'Every live lead',
          headers: const ['Lead ID', 'Lead', 'Stage', 'Executive', 'Village', 'Extent', 'Acres', 'Rate / acre', 'Total value', 'Term', 'Rate as typed'],
          rows: [
            for (final l in byValue)
              [
                l.leadId,
                l.displayName,
                l.status.shortLabel,
                _exec(l),
                l.village.trim(),
                l.landExtent.trim(),
                r(l).acres > 0 ? r(l).acres.toStringAsFixed(2) : '—',
                _money(r(l).perAcre),
                _money(r(l).total),
                r(l).shortTerm.isEmpty ? '—' : r(l).shortTerm,
                r(l).typed,
              ],
          ],
          rowLeads: [for (final l in byValue) [l]],
          fileOnly: true,
        ),
      ],
    );
  }

  // ── Conversion & speed ───────────────────────────────────────────────────

  /// The furthest forward stage a lead is known to have reached.
  static int reachedRank(LandLead l, LeadStageTimeline t) {
    var best = funnelRank(l.status);
    if (l.status == LeadStatus.onHold) {
      best = funnelRank(l.onHoldPreviousStatus);
    }
    for (final c in t.of(l.leadId)) {
      final r = funnelRank(c.to);
      if (r > best) best = r;
      final f = funnelRank(c.from);
      if (f > best) best = f;
    }
    if (l.landownerMeetingCompletedAt != null && best < 1) best = 1;
    return best < 0 ? 0 : best;
  }

  static const _stepLabels = [
    'Added → Owner met',
    'Owner met → Mgmt meeting',
    'Mgmt meeting → Negotiation',
    'Negotiation → Legal',
    'Legal → Signed',
  ];

  static ReportPreviewData conversion(
    List<LandLead> leads,
    ReportPeriod period,
    InsightInputs i,
  ) {
    final cohort = [for (final l in leads) if (period.contains(l.addedOn)) l];
    final reached = {for (final l in cohort) l.leadId: reachedRank(l, i.timeline)};
    DateTime? at(LandLead l, int rank) {
      if (rank == 0) return l.addedOn;
      return i.timeline.firstReached(l.leadId, funnelStages[rank]) ??
          (rank == 1 ? l.landownerMeetingCompletedAt : null);
    }

    final rows = <List<String>>[];
    final rowLeads = <List<LandLead>>[];
    for (var k = 1; k < funnelStages.length; k++) {
      final from = [for (final l in cohort) if (reached[l.leadId]! >= k - 1) l];
      final moved = [for (final l in from) if (reached[l.leadId]! >= k) l];
      final stillHere = [
        for (final l in from)
          if (reached[l.leadId] == k - 1 && !l.status.isTerminal) l,
      ];
      final droppedHere = [
        for (final l in from)
          if (reached[l.leadId] == k - 1 && l.status.isDropped) l,
      ];
      final spans = <int>[];
      for (final l in moved) {
        final a = at(l, k - 1);
        final b = at(l, k);
        if (a != null && b != null && !b.isBefore(a)) {
          spans.add(_day(b).difference(_day(a)).inDays);
        }
      }
      rows.add([
        _stepLabels[k - 1],
        '${from.length}',
        '${moved.length}',
        _pct(moved.length, from.length),
        spans.isEmpty ? '—' : (spans.reduce((a, b) => a + b) / spans.length).round().toString(),
        '${stillHere.length}',
        '${droppedHere.length}',
      ]);
      rowLeads.add(moved);
    }

    final dropped = [for (final l in cohort) if (l.status.isDropped) l];
    final dropAt = <int, List<LandLead>>{};
    for (final l in dropped) {
      (dropAt[reached[l.leadId]!] ??= []).add(l);
    }
    final dropRanks = dropAt.keys.toList()..sort();
    String topReason(List<LandLead> set) {
      final c = <String, int>{};
      for (final l in set) {
        final r = l.dropReason.trim().isEmpty ? 'Not given' : l.dropReason.trim();
        c[r] = (c[r] ?? 0) + 1;
      }
      final e = c.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      return e.isEmpty ? '—' : '${e.first.key} (${e.first.value})';
    }

    final ownerMet = cohort.where((l) => reached[l.leadId]! >= 1).length;
    final mgmtMet = cohort.where((l) => reached[l.leadId]! >= 2).length;
    return ReportPreviewData(
      generatedAt: i.now,
      summary: [
        (label: 'Leads', value: '${cohort.length}'),
        (label: 'Reached owner meeting', value: _pct(ownerMet, cohort.length)),
        (label: 'Reached mgmt meeting', value: _pct(mgmtMet, cohort.length)),
      ],
      sections: [
        ReportPreviewSection(
          title: 'Stage to stage',
          headers: const [
            'Step',
            'Reached first stage',
            'Moved on',
            'Conversion',
            'Average days',
            'Still there',
            'Dropped there',
          ],
          rows: rows,
          rowLeads: rowLeads,
          screenColumns: const [0, 2, 3, 4],
          emptyMessage: 'No leads added in this period.',
        ),
        ReportPreviewSection(
          title: 'Where dropped leads stopped',
          headers: const ['Last stage reached', 'Dropped', 'Share', 'Top reason'],
          rows: [
            for (final k in dropRanks)
              [
                funnelStages[k].shortLabel,
                '${dropAt[k]!.length}',
                _pct(dropAt[k]!.length, dropped.length),
                topReason(dropAt[k]!),
              ],
          ],
          rowLeads: [for (final k in dropRanks) dropAt[k]!],
          screenColumns: const [0, 1, 3],
          emptyMessage: 'No dropped leads.',
        ),
      ],
    );
  }

  // ── Weekly summary ───────────────────────────────────────────────────────

  static ReportPreviewData weekly(List<LandLead> leads, InsightInputs i) {
    final now = i.now;
    final today = _day(now);
    final thisStart = today.subtract(Duration(days: today.weekday - 1));
    final lastStart = thisStart.subtract(const Duration(days: 7));
    final thisWeek = ReportPeriod.custom(thisStart, today);
    final lastWeek =
        ReportPeriod.custom(lastStart, thisStart.subtract(const Duration(days: 1)));
    final ids = {for (final l in leads) l.leadId};
    final firsts = FirstMeetings.of(i.meetings.where((m) => ids.contains(m.leadId)));

    List<LandLead> addedIn(ReportPeriod p) =>
        [for (final l in leads) if (p.contains(l.addedOn)) l];
    int meetingsIn(List<LandLeadMeeting> list, ReportPeriod p) =>
        list.where((m) => p.contains(m.metAt)).length;
    int visitsIn(ReportPeriod p) => i.siteVisits
        .where((v) =>
            ids.contains(v.leadId) &&
            v.visitType == LandLeadSiteVisitType.management &&
            v.approvalStatus != SiteVisitApprovalStatus.rejected &&
            p.contains(v.visitedAt))
        .length;
    int reviewsIn(ReportPeriod p) => i.reviews
        .where((r) => !r.isRejected && ids.contains(r.leadId) && p.contains(r.reviewedAt))
        .length;
    List<(LandLead, StageChange)> changesIn(
        ReportPeriod p, bool Function(StageChange) keep) {
      final out = <(LandLead, StageChange)>[];
      for (final l in leads) {
        for (final c in i.timeline.of(l.leadId)) {
          if (p.contains(c.at) && keep(c)) out.add((l, c));
        }
      }
      out.sort((a, b) => b.$2.at.compareTo(a.$2.at));
      return out;
    }

    bool forward(StageChange c) =>
        funnelRank(c.from) >= 0 && funnelRank(c.to) > funnelRank(c.from);
    bool drop(StageChange c) => c.to == LeadStatus.dropped;
    bool sign(StageChange c) => c.to == LeadStatus.signed;
    double valueOf(List<LandLead> set) =>
        set.fold(0.0, (s, l) => s + (LeadRate.of(l).total ?? 0));

    String change(num a, num b) {
      final d = a - b;
      if (d == 0) return '0';
      return d > 0 ? '+$d' : '−${-d}';
    }

    final newThis = addedIn(thisWeek);
    final newLast = addedIn(lastWeek);
    final fwdThis = changesIn(thisWeek, forward);
    final dropThis = changesIn(thisWeek, drop);
    final measures = <(String, int, int)>[
      ('New leads', newThis.length, newLast.length),
      ('Owner meetings', meetingsIn(firsts.self, thisWeek), meetingsIn(firsts.self, lastWeek)),
      ('Management meetings', meetingsIn(firsts.management, thisWeek),
          meetingsIn(firsts.management, lastWeek)),
      ('Management site visits', visitsIn(thisWeek), visitsIn(lastWeek)),
      ('Reviews logged', reviewsIn(thisWeek), reviewsIn(lastWeek)),
      ('Moved a stage forward', fwdThis.length, changesIn(lastWeek, forward).length),
      ('Dropped', dropThis.length, changesIn(lastWeek, drop).length),
      ('Signed', changesIn(thisWeek, sign).length, changesIn(lastWeek, sign).length),
    ];
    final live = _live(leads);
    final overdueNow = [
      for (final l in live)
        if (i.latestReviews[l.leadId]?.nextReviewDate?.isBefore(today) ?? false) l,
    ];

    return ReportPreviewData(
      generatedAt: now,
      summary: [
        (label: 'New leads', value: '${newThis.length}'),
        (label: 'Moved forward', value: '${fwdThis.length}'),
        (label: 'Dropped', value: '${dropThis.length}'),
      ],
      sections: [
        ReportPreviewSection(
          title: 'This week (${_short.format(thisStart)} – ${_short.format(today)}) vs last week',
          headers: const ['Measure', 'This week', 'Last week', 'Change'],
          fixed: true,
          rows: [
            for (final (label, a, b) in measures) [label, '$a', '$b', change(a, b)],
            [
              'Value of new leads',
              _money(valueOf(newThis)),
              _money(valueOf(newLast)),
              '',
            ],
          ],
        ),
        ReportPreviewSection(
          title: 'Right now',
          headers: const ['Measure', 'Count'],
          rows: [
            ['Live leads', '${live.length}'],
            ['Reviews overdue', '${overdueNow.length}'],
            ['Live pipeline value', '≈ ${_money(valueOf(live))}'],
          ],
          rowLeads: [live, overdueNow, live],
        ),
        ReportPreviewSection(
          title: 'Moved forward this week',
          headers: const ['Lead ID', 'Lead', 'Executive', 'From', 'To', 'Date'],
          rows: [
            for (final (l, c) in fwdThis)
              [l.leadId, l.displayName, _exec(l), c.from!.shortLabel, c.to!.shortLabel, _short.format(c.at)],
          ],
          rowLeads: [for (final (l, _) in fwdThis) [l]],
          screenColumns: const [1, 2, 4, 5],
          emptyMessage: 'No stage moves this week.',
        ),
        ReportPreviewSection(
          title: 'Dropped this week',
          headers: const ['Lead ID', 'Lead', 'Executive', 'Reason', 'Date'],
          rows: [
            for (final (l, c) in dropThis)
              [
                l.leadId,
                l.displayName,
                _exec(l),
                c.reason.isNotEmpty ? c.reason : (l.dropReason.trim().isEmpty ? '—' : l.dropReason.trim()),
                _short.format(c.at),
              ],
          ],
          rowLeads: [for (final (l, _) in dropThis) [l]],
          screenColumns: const [1, 2, 3],
          emptyMessage: 'Nothing dropped this week.',
        ),
        ReportPreviewSection(
          title: 'New leads this week',
          headers: const ['Lead ID', 'Lead', 'Executive', 'Village', 'Rate / acre', 'Value'],
          rows: [
            for (final l in newThis)
              () {
                final r = LeadRate.of(l);
                return [l.leadId, l.displayName, _exec(l), l.village.trim(), _money(r.perAcre), _money(r.total)];
              }(),
          ],
          rowLeads: [for (final l in newThis) [l]],
          screenColumns: const [1, 2, 4, 5],
          emptyMessage: 'No new leads this week.',
        ),
      ],
    );
  }

  // ── Review discipline ────────────────────────────────────────────────────

  static ReportPreviewData discipline(List<LandLead> leads, InsightInputs i) {
    final now = i.now;
    final today = _day(now);
    final live = _live(leads);
    final visited = {
      for (final v in i.siteVisits)
        if (v.visitType == LandLeadSiteVisitType.management &&
            v.approvalStatus != SiteVisitApprovalStatus.rejected)
          v.leadId,
    };
    LeadReview? latest(LandLead l) => i.latestReviews[l.leadId];
    bool onTrack(LandLead l) {
      final n = latest(l)?.nextReviewDate;
      return n != null && !n.isBefore(today);
    }

    bool overdue(LandLead l) =>
        latest(l)?.nextReviewDate?.isBefore(today) ?? false;
    bool never(LandLead l) => latest(l) == null;
    bool noDate(LandLead l) => latest(l) != null && latest(l)!.nextReviewDate == null;
    bool noVisit(LandLead l) => !visited.contains(l.leadId);
    final execs = _byExec(live);
    final noVisitList = [for (final l in live) if (noVisit(l)) l]
      ..sort((a, b) {
        final c = funnelRank(b.status).compareTo(funnelRank(a.status));
        return c != 0 ? c : a.addedOn.compareTo(b.addedOn);
      });

    return ReportPreviewData(
      generatedAt: now,
      summary: [
        (label: 'Reviews on track', value: _pct(live.where(onTrack).length, live.length)),
        (label: 'Overdue', value: '${live.where(overdue).length}'),
        (label: 'No mgmt visit', value: '${noVisitList.length}'),
      ],
      sections: [
        ReportPreviewSection(
          title: 'By executive',
          headers: const [
            'Executive',
            'Live leads',
            'On track',
            'Overdue',
            'Never reviewed',
            'No next date',
            'No mgmt visit',
          ],
          rows: [
            for (final e in execs)
              [
                e.key,
                '${e.value.length}',
                _pct(e.value.where(onTrack).length, e.value.length),
                '${e.value.where(overdue).length}',
                '${e.value.where(never).length}',
                '${e.value.where(noDate).length}',
                '${e.value.where(noVisit).length}',
              ],
          ],
          rowLeads: [
            for (final e in execs) [for (final l in e.value) if (overdue(l) || never(l)) l],
          ],
          screenColumns: const [0, 2, 3, 4, 6],
          emptyMessage: 'No live leads.',
        ),
        ReportPreviewSection(
          title: 'Live leads management has not visited',
          headers: const ['Lead ID', 'Lead', 'Executive', 'Stage', 'Days old'],
          rows: [
            for (final l in noVisitList)
              [l.leadId, l.displayName, _exec(l), l.status.shortLabel, '${_daysSince(l.addedOn, now)}'],
          ],
          rowLeads: [for (final l in noVisitList) [l]],
          screenColumns: const [0, 1, 2, 3],
          emptyMessage: 'Management has visited every live lead.',
        ),
      ],
    );
  }
}
