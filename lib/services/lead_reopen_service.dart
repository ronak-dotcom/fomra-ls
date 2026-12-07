import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/land_lead.dart';
import '../models/lead_reopen_request.dart';
import 'app_store.dart';
import 'approval_chain.dart';
import 'auth_service.dart';
import 'land_lead_service.dart';
import 'notifications_service.dart';
import 'role_access.dart';
import 'my_requests_service.dart';

/// Reopening a dropped lead: Management, a Reporting Manager or a Head does
/// it straight away; an executive asks, and one of them (their RM, their
/// Head or Management) approves - which reopens the lead - or rejects it
/// with a reason. Both sides are notified.
class LeadReopenService {
  static SupabaseClient get _db => Supabase.instance.client;
  static const _table = 'lead_reopen_requests';

  /// Management / RM / Head reopen directly and decide requests.
  static bool get canReopenDirectly => RoleAccess.canApprove;

  static String get _me =>
      (AuthService.instance.currentUser?.email ?? '').trim().toLowerCase();

  static String _leadLabel(String leadId) {
    final name = AppStore.instance.displayNameForLeadId(leadId);
    return name.startsWith('Lead #') ? name : '#$leadId $name';
  }

  /// Whether the signed-in user may approve / reject [r].
  static bool canDecide(LeadReopenRequest r) {
    if (!r.isPending || !canReopenDirectly) return false;
    if (AuthService.instance.isManagement) return true;
    final me = _me;
    if (me.isEmpty || me == r.requestedByEmail) return false;
    return ApprovalChain.chainFor(r.requestedByEmail)
        .any((s) => s.approverEmail.trim().toLowerCase() == me);
  }

  /// The pending request on [leadId], if any.
  static Future<LeadReopenRequest?> pendingFor(String leadId) async {
    try {
      final rows = await _db
          .from(_table)
          .select()
          .eq('lead_id', leadId)
          .eq('status', 'pending')
          .order('requested_at', ascending: false)
          .limit(1);
      final list = rows as List;
      return list.isEmpty
          ? null
          : LeadReopenRequest.fromJson(Map<String, dynamic>.from(list.first));
    } catch (_) {
      return null;
    }
  }

  /// The latest decided request on [leadId] (to show a rejection), if any.
  static Future<LeadReopenRequest?> latestFor(String leadId) async {
    try {
      final rows = await _db
          .from(_table)
          .select()
          .eq('lead_id', leadId)
          .order('requested_at', ascending: false)
          .limit(1);
      final list = rows as List;
      return list.isEmpty
          ? null
          : LeadReopenRequest.fromJson(Map<String, dynamic>.from(list.first));
    } catch (_) {
      return null;
    }
  }

  /// Executive: asks to reopen [leadId] into [target], and tells the
  /// approvers (bell + phone).
  static Future<LeadReopenRequest> request({
    required String leadId,
    required LeadStatus target,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) {
      throw ArgumentError('A reason is required.');
    }
    if (target.isTerminal) {
      throw ArgumentError('Pick an active stage to reopen into.');
    }
    final user = AuthService.instance.currentUser;
    final row = await _db
        .from(_table)
        .insert({
          'lead_id': leadId,
          'target_status': target.name,
          'reason': reason.trim(),
          'requested_by_name': user?.fullName ?? '',
          'requested_by_email': _me,
          'status': 'pending',
        })
        .select()
        .single();
    final req = LeadReopenRequest.fromJson(Map<String, dynamic>.from(row));
    final audiences = {
      for (final step in ApprovalChain.chainFor(_me))
        ApprovalChain.audienceFor(step),
    };
    for (final a in audiences) {
      try {
        await NotificationsService.create(
          audience: a,
          type: 'pending_approval',
          title: 'Request to reopen a dropped lead',
          message: '${req.requestedByName} asks to reopen '
              '${_leadLabel(leadId)} into ${target.label}: ${req.reason}',
          leadId: leadId,
          referenceId: req.id,
        );
      } catch (_) {
        // Saved; it still shows in Approvals.
      }
    }
    MyRequestsService.bump();
    return req;
  }

  /// Requests waiting on the signed-in user, newest first.
  static Future<List<LeadReopenRequest>> pendingForMe() async {
    if (!canReopenDirectly) return const [];
    try {
      final rows = await _db
          .from(_table)
          .select()
          .eq('status', 'pending')
          .order('requested_at', ascending: false)
          .limit(200);
      return [
        for (final r in rows as List)
          if (canDecide(LeadReopenRequest.fromJson(Map<String, dynamic>.from(r))))
            LeadReopenRequest.fromJson(Map<String, dynamic>.from(r)),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// A pending request settled by reopening the lead directly: marked
  /// approved, and the executive told.
  static Future<void> markDone(LeadReopenRequest r) async {
    final user = AuthService.instance.currentUser;
    await _db.from(_table).update({
      'status': 'approved',
      'decided_by': user?.fullName ?? '',
      'decided_by_email': _me,
      'decided_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', r.id).eq('status', 'pending');
    if (r.requestedByEmail.isNotEmpty) {
      await NotificationsService.create(
        audience: r.requestedByEmail,
        type: 'verification',
        title: 'Lead reopened',
        message: '${user?.fullName ?? 'Your manager'} reopened '
            '${_leadLabel(r.leadId)}.',
        leadId: r.leadId,
        referenceId: r.id,
      );
    }
  }

  /// Approves (reopens the lead into the requested stage) or rejects with
  /// [reason], and tells the executive.
  static Future<void> decide(
    LeadReopenRequest r, {
    required bool approve,
    String reason = '',
  }) async {
    if (!canDecide(r)) throw Exception('This request is not waiting on you.');
    if (!approve && reason.trim().isEmpty) {
      throw ArgumentError('A reason is required to reject.');
    }
    final user = AuthService.instance.currentUser;
    if (approve) {
      await LandLeadService.reopenDropped(
        leadId: r.leadId,
        targetStatus: r.targetStatus,
        reason: 'Requested by ${r.requestedByName}: ${r.reason}',
      );
      final lead =
          AppStore.instance.leads.where((l) => l.leadId == r.leadId).firstOrNull;
      if (lead != null) {
        AppStore.instance.replaceLead(lead.copyWith(
            status: r.targetStatus, dropReason: '', dropNotes: ''));
      }
    }
    await _db.from(_table).update({
      'status': approve ? 'approved' : 'rejected',
      'decided_by': user?.fullName ?? '',
      'decided_by_email': _me,
      'decided_at': DateTime.now().toUtc().toIso8601String(),
      'reject_reason': approve ? '' : reason.trim(),
    }).eq('id', r.id);
    final to = r.requestedByEmail;
    try {
      await NotificationsService.create(
        audience: to.isEmpty ? 'employee' : to,
        type: approve ? 'verification' : 'alert',
        title: approve ? 'Lead reopened' : 'Reopen request rejected',
        message: approve
            ? '${user?.fullName ?? 'Your manager'} reopened '
                '${_leadLabel(r.leadId)} into ${r.targetStatus.label}.'
            : '${user?.fullName ?? 'Your manager'} did not reopen '
                '${_leadLabel(r.leadId)}: ${reason.trim()}',
        leadId: r.leadId,
        referenceId: r.id,
      );
    } catch (_) {}
  }
}
