import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/my_request.dart';
import '../utils/request_status.dart';
import 'approval_chain.dart';
import 'auth_service.dart';

/// The requests the signed-in person has sent for approval — drop, info
/// change, rename, project signed, reopen, property review, management
/// visit — and where each one stands, so an executive can see what is
/// still waiting and what was approved or rejected.
abstract final class MyRequestsService {
  static SupabaseClient get _db => Supabase.instance.client;

  /// Bumped whenever this person sends a request, so open screens reload.
  static final ValueNotifier<int> changed = ValueNotifier(0);

  static void bump() => changed.value++;

  static String get _me =>
      (AuthService.instance.currentUser?.email ?? '').trim().toLowerCase();

  /// Everything still waiting, plus what was decided in the last [days]
  /// days; only [leadId]'s when given. Waiting first.
  static Future<List<MyRequest>> load({String? leadId, int days = 30}) async {
    final me = _me;
    if (me.isEmpty) return const [];
    final since = DateTime.now().subtract(Duration(days: days));

    Future<List<MyRequest>> read(
      String table,
      String byColumn,
      MyRequest? Function(Map<String, dynamic>) parse, {
      PostgrestFilterBuilder<List<Map<String, dynamic>>> Function(
              PostgrestFilterBuilder<List<Map<String, dynamic>>>)?
          extra,
    }) async {
      try {
        var q = _db.from(table).select().eq(byColumn, me);
        if (leadId != null) q = q.eq('lead_id', leadId);
        if (extra != null) q = extra(q);
        final rows = await q.limit(400);
        return [
          for (final r in rows)
            if (parse(Map<String, dynamic>.from(r)) case final MyRequest m)
              m,
        ];
      } catch (e) {
        debugPrint('[my-requests] $table: $e');
        return const [];
      }
    }

    final all = await Future.wait([
      read('lead_change_requests', 'requested_by_email', fromChangeRow),
      read('land_lead_rename_requests', 'requested_by_email', fromRenameRow),
      read('land_lead_signed_requests', 'requested_by_email', fromSignedRow),
      read('lead_reopen_requests', 'requested_by_email', fromReopenRow),
      read('lead_reviews', 'reviewed_by_email', fromReviewRow),
      read('land_lead_site_visits', 'requested_by_email', fromVisitRow,
          extra: (q) => q.not('approval_status', 'is', null)),
      read('notifications', 'created_by_email', fromDropNotice,
          extra: (q) => q.like('title', 'Drop request · %')),
    ]);
    final out = [
      for (final list in all)
        for (final r in list)
          if (_keep(r, since)) r,
    ]..sort(MyRequest.compare);
    return out;
  }

  /// Waiting, or decided / sent since [since]. Approved property reviews
  /// are left out: they are routine (dozens a month) and would bury the
  /// rest; a rejected one is kept, it needs acting on.
  static bool keep(MyRequest r, DateTime since) => _keep(r, since);

  static bool _keep(MyRequest r, DateTime since) {
    if (r.isWaiting) return true;
    if (r.kind == MyRequestKind.review && r.state == RequestState.approved) {
      return false;
    }
    return !r.sentAt.isBefore(since) ||
        (r.decidedAt != null && !r.decidedAt!.isBefore(since));
  }

  // ── Rows → requests (public for tests) ────────────────────────────────

  static DateTime? _at(Object? v) =>
      v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

  static String _s(Object? v) => (v ?? '').toString().trim();

  /// pending / approved / rejected, with "Closed: lead dropped" and
  /// "Replaced by a newer request" counted as closed.
  static RequestState stateOf(String status, {String by = '', String note = ''}) {
    if (status == 'pending') return RequestState.waiting;
    if (note.startsWith('Closed:') ||
        note.startsWith('Replaced ') ||
        by.startsWith('Closed:') ||
        by == 'System') {
      return RequestState.closed;
    }
    return switch (status) {
      'approved' => RequestState.approved,
      'rejected' => RequestState.rejected,
      _ => RequestState.closed,
    };
  }

  static String _decider(String by) =>
      by.startsWith('Closed:') || by == 'System' ? '' : by;

  static String _with(Object? level) =>
      ApprovalLevel.parse(level?.toString()).label;

  static MyRequest? fromChangeRow(Map<String, dynamic> r) {
    final changes = r['changes'];
    final lines = <String>[];
    if (changes is Map) {
      for (final e in changes.values) {
        if (e is! Map) continue;
        final label = _s(e['label']);
        final from = _s(e['old']);
        final to = _s(e['new']);
        lines.add('$label: ${from.isEmpty ? '(blank)' : from} → '
            '${to.isEmpty ? '(blank)' : to}');
      }
    }
    final by = _s(r['reviewed_by_name']);
    final note = _s(r['rejection_reason']);
    return MyRequest(
      kind: MyRequestKind.infoChange,
      leadId: _s(r['lead_id']),
      summary: lines.join('\n'),
      sentAt: _at(r['created_at']) ?? DateTime.now(),
      state: stateOf(_s(r['status']), by: by, note: note),
      waitingWith: 'Management',
      decidedBy: _decider(by),
      decidedAt: _at(r['reviewed_at']),
      reason: note,
    );
  }

  static MyRequest? fromRenameRow(Map<String, dynamic> r) {
    final by = _s(r['reviewed_by_name']);
    final note = _s(r['rejection_reason']);
    return MyRequest(
      kind: MyRequestKind.rename,
      leadId: _s(r['lead_id']),
      summary: '"${_s(r['previous_name'])}" → "${_s(r['requested_name'])}"',
      sentAt: _at(r['created_at']) ?? DateTime.now(),
      state: stateOf(_s(r['status']), by: by, note: note),
      waitingWith: 'Management',
      decidedBy: _decider(by),
      decidedAt: _at(r['reviewed_at']),
      reason: note,
    );
  }

  static MyRequest? fromSignedRow(Map<String, dynamic> r) {
    final by = _s(r['reviewed_by_name']);
    return MyRequest(
      kind: MyRequestKind.signed,
      leadId: _s(r['lead_id']),
      summary: _s(r['note']),
      sentAt: _at(r['created_at']) ?? DateTime.now(),
      state: stateOf(_s(r['status']), by: by),
      waitingWith: _with(r['approval_level']),
      decidedBy: _decider(by),
      decidedAt: _at(r['reviewed_at']),
    );
  }

  static MyRequest? fromReopenRow(Map<String, dynamic> r) {
    final by = _s(r['decided_by']);
    final note = _s(r['reject_reason']);
    return MyRequest(
      kind: MyRequestKind.reopen,
      leadId: _s(r['lead_id']),
      summary: _s(r['reason']),
      sentAt: _at(r['requested_at']) ?? DateTime.now(),
      state: stateOf(_s(r['status']), by: by, note: note),
      waitingWith: 'Management',
      decidedBy: _decider(by),
      decidedAt: _at(r['decided_at']),
      reason: note,
    );
  }

  static MyRequest? fromReviewRow(Map<String, dynamic> r) {
    final status = _s(r['status']);
    final by = _s(r['decided_by']);
    final note = _s(r['reject_reason']);
    return MyRequest(
      kind: MyRequestKind.review,
      leadId: _s(r['lead_id']),
      summary: _s(r['notes']),
      sentAt: _at(r['created_at']) ?? _at(r['reviewed_at']) ?? DateTime.now(),
      state: stateOf(status, by: by, note: note),
      waitingWith: 'approval',
      decidedBy: _decider(by),
      decidedAt: _at(r['decided_at']),
      reason: note,
    );
  }

  static MyRequest? fromVisitRow(Map<String, dynamic> r) {
    final status = _s(r['approval_status']);
    if (status.isEmpty) return null;
    final by = _s(r['reviewed_by_name']);
    final note = _s(r['management_notes']);
    final state = stateOf(status, by: by, note: note);
    return MyRequest(
      kind: MyRequestKind.managementVisit,
      leadId: _s(r['lead_id']),
      summary: '',
      sentAt: _at(r['created_at']) ?? DateTime.now(),
      state: state,
      waitingWith: _with(r['approval_level']),
      decidedBy: _decider(by),
      decidedAt: _at(r['reviewed_at']),
      reason: state == RequestState.rejected ? note : '',
    );
  }

  /// A drop request is the notice itself ("Drop request · <reason>").
  static MyRequest? fromDropNotice(Map<String, dynamic> r) {
    final title = _s(r['title']);
    const prefix = 'Drop request · ';
    if (!title.startsWith(prefix)) return null;
    final outcome = _s(r['outcome']);
    final resolved = _at(r['resolved_at']);
    final state = switch (outcome) {
      'approved' => RequestState.approved,
      'rejected' => RequestState.rejected,
      'closed' => RequestState.closed,
      _ => resolved == null ? RequestState.waiting : RequestState.closed,
    };
    final audience = _s(r['audience']).toLowerCase();
    return MyRequest(
      kind: MyRequestKind.drop,
      leadId: _s(r['lead_id']),
      summary: title.substring(prefix.length),
      sentAt: _at(r['created_at']) ?? DateTime.now(),
      state: state,
      waitingWith: audience == 'management' ? 'Management' : 'your manager',
      decidedBy: _s(r['resolved_by']),
      decidedAt: resolved,
    );
  }
}
