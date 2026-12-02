import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/land_lead.dart';

/// One recorded stage change of a lead.
class StageChange {
  final String leadId;

  /// Null when the old / new value isn't a stage (e.g. blank).
  final LeadStatus? from;
  final LeadStatus? to;
  final DateTime at;

  /// The drop reason, when [to] is Dropped.
  final String reason;

  const StageChange({
    required this.leadId,
    this.from,
    this.to,
    required this.at,
    this.reason = '',
  });

  /// "prospectMeetingCompleted", "dropped:Price / Budget Mismatch",
  /// "negotiation (reopen #1: …)" → the stage and any reason.
  static (LeadStatus?, String) readValue(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return (null, '');
    final m = RegExp(r'^([A-Za-z_]+)\s*(?::\s*(.*))?').firstMatch(t);
    if (m == null) return (null, '');
    final name = m.group(1)!;
    for (final s in LeadStatus.values) {
      if (s.name == name) return (s, (m.group(2) ?? '').trim());
    }
    return (null, '');
  }

  factory StageChange.fromRow(Map<String, dynamic> r) {
    final (from, _) = readValue(r['old_value'] as String? ?? '');
    final (to, reason) = readValue(r['new_value'] as String? ?? '');
    return StageChange(
      leadId: r['lead_id'] as String,
      from: from,
      to: to,
      at: DateTime.parse(r['changed_at'] as String).toLocal(),
      reason: to == LeadStatus.dropped ? reason : '',
    );
  }
}

/// Recorded stage changes (from the audit log, since August 2026), for the
/// leads the signed-in user may open.
class StageHistoryService {
  static Future<List<StageChange>> load() async {
    try {
      final rows =
          await Supabase.instance.client.rpc('lead_stage_history') as List;
      return [
        for (final r in rows) StageChange.fromRow(Map<String, dynamic>.from(r)),
      ];
    } catch (e) {
      debugPrint('[stage-history] $e');
      return const [];
    }
  }
}

/// Stage history per lead, oldest first, with the questions reports ask.
class LeadStageTimeline {
  final Map<String, List<StageChange>> _byLead;

  LeadStageTimeline(Iterable<StageChange> changes) : _byLead = {} {
    for (final c in changes) {
      (_byLead[c.leadId] ??= []).add(c);
    }
    for (final list in _byLead.values) {
      list.sort((a, b) => a.at.compareTo(b.at));
    }
  }

  List<StageChange> of(String leadId) => _byLead[leadId] ?? const [];

  /// When the lead moved into the stage it is in now (its added date when
  /// no change was recorded).
  DateTime enteredCurrentStage(LandLead l) {
    final changes = of(l.leadId);
    for (final c in changes.reversed) {
      if (c.to == l.status) return c.at;
    }
    return l.addedOn;
  }

  /// When the lead first reached [s], if recorded.
  DateTime? firstReached(String leadId, LeadStatus s) {
    for (final c in of(leadId)) {
      if (c.to == s) return c.at;
    }
    return null;
  }
}

/// The forward path a land takes, in order.
const funnelStages = <LeadStatus>[
  LeadStatus.prospectMeetingPending,
  LeadStatus.prospectMeetingCompleted,
  LeadStatus.managementMeetingCompleted,
  LeadStatus.negotiation,
  LeadStatus.legal,
  LeadStatus.signed,
];

/// Position on [funnelStages], or -1 (Dropped / On Hold).
int funnelRank(LeadStatus? s) => s == null ? -1 : funnelStages.indexOf(s);
