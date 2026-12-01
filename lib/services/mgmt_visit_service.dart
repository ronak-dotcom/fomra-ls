import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/land_lead.dart';
import '../models/land_lead_site_visit.dart';
import '../models/mgmt_visit_plan.dart';
import '../utils/lead_location_parser.dart';
import 'app_store.dart';
import 'auth_service.dart';
import 'land_lead_site_visit_service.dart';
import 'notifications_service.dart';

/// Management site visits: which sites management still has to see, and
/// the one open shortlist for the next visit day (anyone adds, management
/// confirms, sites are ticked Visited / Skipped on the day).
class MgmtVisitService extends ChangeNotifier {
  MgmtVisitService._();
  static final instance = MgmtVisitService._();

  static SupabaseClient get _db => Supabase.instance.client;
  static const _select = '*, mgmt_visit_stops(*)';

  bool _loaded = false;
  Object? lastError;
  Set<String> _visited = {};
  MgmtVisitPlan? _open;
  MgmtVisitPlan? _lastDone;

  bool get isLoaded => _loaded;

  /// Leads with a management site visit (approved or awaiting approval).
  Set<String> get visitedLeadIds => _visited;

  /// The shortlist being planned or visited (draft / confirmed), if any.
  MgmtVisitPlan? get open => _open;

  /// The last finished visit day.
  MgmtVisitPlan? get lastDone => _lastDone;

  static bool get canConfirm => AuthService.instance.isManagement;
  static String get _me => AuthService.instance.currentUser?.fullName ?? '';
  static String get _myEmail =>
      (AuthService.instance.currentUser?.email ?? '').trim().toLowerCase();

  @visibleForTesting
  void debugSeed({
    Set<String> visited = const {},
    MgmtVisitPlan? open,
    MgmtVisitPlan? lastDone,
  }) {
    _visited = {...visited};
    _open = open;
    _lastDone = lastDone;
    _loaded = true;
    notifyListeners();
  }

  Future<void> ensureLoaded({bool force = false}) async {
    if (_loaded && !force) return;
    try {
      final visits = <String>{};
      for (var from = 0;; from += 1000) {
        final rows = await _db
            .from('land_lead_site_visits')
            .select('lead_id')
            .eq('visit_type', LandLeadSiteVisitType.management.dbValue)
            .neq('approval_status', SiteVisitApprovalStatus.rejected.dbValue)
            .range(from, from + 999);
        for (final r in rows as List) {
          visits.add((r as Map)['lead_id'] as String);
        }
        if (rows.length < 1000) break;
      }
      final open = await _db
          .from('mgmt_visit_plans')
          .select(_select)
          .inFilter('status', ['draft', 'confirmed'])
          .maybeSingle();
      final done = await _db
          .from('mgmt_visit_plans')
          .select(_select)
          .eq('status', 'done')
          .order('closed_at', ascending: false)
          .limit(1)
          .maybeSingle();
      _visited = visits;
      _open = open == null ? null : MgmtVisitPlan.fromJson(open);
      _lastDone = done == null ? null : MgmtVisitPlan.fromJson(done);
      _loaded = true;
      lastError = null;
    } catch (e) {
      lastError = e;
    }
    notifyListeners();
  }

  // ── Shortlist ─────────────────────────────────────────────────────────

  Future<String> _openPlanId() async {
    final open = _open;
    if (open != null) return open.id;
    try {
      final row = await _db
          .from('mgmt_visit_plans')
          .insert({
            'status': 'draft',
            'proposed_by_name': _me,
            'proposed_by_email': _myEmail,
          })
          .select('id')
          .single();
      return row['id'] as String;
    } on PostgrestException catch (e) {
      // Someone else started one a moment ago: use theirs.
      if (e.code != '23505') rethrow;
      await ensureLoaded(force: true);
      return _open!.id;
    }
  }

  /// Adds sites to the shortlist (starting one when there is none).
  Future<void> addLeads(List<LandLead> leads) async {
    final planId = await _openPlanId();
    final have = {...?_open?.stops.map((s) => s.leadId)};
    final rows = [
      for (final l in leads)
        if (!have.contains(l.leadId))
          () {
            final pin = parseLeadGps(l.gpsCoordinates);
            return {
              'plan_id': planId,
              'lead_id': l.leadId,
              'lead_label': l.displayName,
              'village': l.village.trim(),
              'executive_name': l.createdByName.trim(),
              'lat': pin?.latitude,
              'lng': pin?.longitude,
              'added_by_name': _me,
            };
          }(),
    ];
    if (rows.isNotEmpty) {
      await _db.from('mgmt_visit_stops').insert(rows);
    }
    await ensureLoaded(force: true);
  }

  Future<void> removeLead(String leadId) async {
    final open = _open;
    if (open == null) return;
    await _db
        .from('mgmt_visit_stops')
        .delete()
        .eq('plan_id', open.id)
        .eq('lead_id', leadId);
    await ensureLoaded(force: true);
  }

  Future<void> setDate(DateTime? date) async {
    final open = _open;
    if (open == null) return;
    await _db.from('mgmt_visit_plans').update({
      'visit_date': date == null ? null : DateFormat('yyyy-MM-dd').format(date),
    }).eq('id', open.id);
    await ensureLoaded(force: true);
  }

  static String dateLabel(DateTime? d) =>
      d == null ? 'date not set' : DateFormat('EEE d MMM').format(d);

  /// Asks management to confirm the shortlist.
  Future<void> askToConfirm() async {
    final open = _open;
    if (open == null) return;
    await NotificationsService.create(
      audience: 'management',
      type: 'mgmt_visit',
      title: 'Management visit shortlist to confirm',
      message: '${_me.isEmpty ? 'The team' : _me} shortlisted '
          '${open.stops.length} site${open.stops.length == 1 ? '' : 's'} '
          'for the next management visit (${dateLabel(open.visitDate)}).',
      referenceId: open.id,
    );
  }

  /// Management: confirms the shortlist and tells each executive which of
  /// their sites are on it.
  Future<void> confirm() async {
    final open = _open;
    if (open == null) return;
    await _db.from('mgmt_visit_plans').update({
      'status': 'confirmed',
      'confirmed_by_name': _me,
      'confirmed_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', open.id);
    final byExec = <String, List<String>>{};
    for (final s in open.stops) {
      (byExec[s.executiveName.trim().toLowerCase()] ??= []).add('#${s.leadId}');
    }
    for (final e in byExec.entries) {
      final email = _emailForName(e.key);
      if (email == null) continue;
      try {
        await NotificationsService.create(
          audience: email,
          type: 'mgmt_visit',
          title: 'Management visit ${dateLabel(open.visitDate)}',
          message: 'Your site${e.value.length == 1 ? '' : 's'} '
              '${e.value.join(', ')} ${e.value.length == 1 ? 'is' : 'are'} on '
              'it. Please make sure the owner or broker can be there.',
          referenceId: open.id,
        );
      } catch (_) {}
    }
    await ensureLoaded(force: true);
  }

  static String? _emailForName(String lowerName) {
    for (final p in AppStore.instance.employees) {
      if (p.fullName.trim().toLowerCase() == lowerName &&
          p.email.trim().isNotEmpty) {
        return p.email.trim().toLowerCase();
      }
    }
    return null;
  }

  /// On the day: logs the management site visit (no approval needed: the
  /// plan was confirmed by management) and ticks the stop.
  Future<void> markVisited(MgmtVisitStop stop) async {
    final visit = await LandLeadSiteVisitService.markDone(
      leadId: stop.leadId,
      visitedAt: DateTime.now(),
      visitType: LandLeadSiteVisitType.management,
      preApproved: true,
    );
    await _tick(stop, {'outcome': 'visited', 'site_visit_id': visit.id});
  }

  Future<void> markSkipped(MgmtVisitStop stop, String reason) =>
      _tick(stop, {'outcome': 'skipped', 'skip_reason': reason.trim()});

  Future<void> _tick(MgmtVisitStop stop, Map<String, dynamic> change) async {
    await _db
        .from('mgmt_visit_stops')
        .update({
          ...change,
          'decided_by_name': _me,
          'decided_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('plan_id', stop.planId)
        .eq('lead_id', stop.leadId);
    await ensureLoaded(force: true);
  }

  /// Management: ends the visit day. Sites not visited stay due.
  Future<void> finish() async {
    final open = _open;
    if (open == null) return;
    await _db.from('mgmt_visit_plans').update({
      'status': 'done',
      'closed_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', open.id);
    await ensureLoaded(force: true);
  }

  /// Drops the draft shortlist (management, or whoever started it).
  Future<void> discard() async {
    final open = _open;
    if (open == null) return;
    await _db.from('mgmt_visit_plans').delete().eq('id', open.id);
    await ensureLoaded(force: true);
  }

  /// Whether the signed-in person may discard the draft.
  static bool canDiscard(MgmtVisitPlan p) =>
      canConfirm ||
      (p.isDraft &&
          p.proposedByEmail.trim().toLowerCase() == _myEmail &&
          _myEmail.isNotEmpty);

  /// Whether the signed-in person may add / remove sites now.
  static bool canChange(MgmtVisitPlan? p) =>
      p == null || p.isDraft || (p.isConfirmed && canConfirm);
}
