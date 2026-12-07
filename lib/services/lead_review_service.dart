import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/employee_profile.dart';
import '../models/lead_review.dart';
import 'app_store.dart';
import 'approval_chain.dart';
import 'auth_service.dart';
import 'notifications_service.dart';
import 'role_access.dart';
import 'team_hierarchy.dart';
import 'my_requests_service.dart';

/// Property reviews on a lead. The Reporting Manager, Head or Management
/// mark a property reviewed directly; an executive's review waits for one of
/// them (their RM, their Head or Management) to approve it. Only approved
/// reviews count as "reviewed". Degrades gracefully when the `lead_reviews`
/// table is missing (reads return empty, writes throw).
class LeadReviewService {
  static SupabaseClient get _db => Supabase.instance.client;
  static const _table = 'lead_reviews';

  /// RM / Head / Management: their review counts straight away, and they
  /// approve executives' reviews.
  static bool get canReview => RoleAccess.canApprove;

  static String get _me =>
      (AuthService.instance.currentUser?.email ?? '').trim().toLowerCase();

  /// Whether the signed-in user may approve / reject [r]: Management any
  /// executive's; an RM / Head those of executives who report to them.
  static bool canDecide(LeadReview r) {
    if (!r.isPending || !canReview) return false;
    if (AuthService.instance.isManagement) return true;
    final me = _me;
    if (me.isEmpty || me == r.reviewedByEmail) return false;
    return ApprovalChain.chainFor(r.reviewedByEmail)
        .any((s) => s.approverEmail.trim().toLowerCase() == me);
  }

  /// How the current reviewer is labelled on the review.
  static String get currentReviewerRole {
    if (AuthService.instance.isManagement) return 'Management';
    final d = TeamHierarchy.currentDesignation;
    if (d == EmployeeDesignations.head) return 'Head';
    if (d == EmployeeDesignations.reportingManager) return 'Reporting Manager';
    return d.trim().isEmpty ? 'Executive' : d;
  }

  /// Every review logged (approved or waiting for approval) on the leads
  /// the user can see, newest first. Empty when it can't be read.
  static Future<List<LeadReview>> allLogged() async {
    try {
      final rows = await _db
          .from(_table)
          .select()
          .neq('status', 'rejected')
          .order('reviewed_at', ascending: false)
          .limit(10000);
      return (rows as List)
          .map((r) => LeadReview.fromJson(Map<String, dynamic>.from(r)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Every review for a lead, newest first.
  static Future<List<LeadReview>> getForLead(String leadId) async {
    try {
      final rows = await _db
          .from(_table)
          .select()
          .eq('lead_id', leadId)
          .order('reviewed_at', ascending: false);
      return (rows as List)
          .map((r) => LeadReview.fromJson(Map<String, dynamic>.from(r)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Records that the current user reviewed [leadId] now, with an optional
  /// note and date for the next review.
  static Future<LeadReview> create({
    required String leadId,
    String notes = '',
    DateTime? nextReviewDate,
    String? id,
    DateTime? reviewedAt,
  }) async {
    final user = AuthService.instance.currentUser;
    final direct = canReview;
    final now = (reviewedAt ?? DateTime.now()).toUtc().toIso8601String();
    final row = await _db
        .from(_table)
        .insert({
          if (id != null) 'id': id,
          'lead_id': leadId,
          'reviewed_at': now,
          'reviewed_by': user?.fullName ?? '',
          'reviewed_by_email': _me,
          'reviewer_role': currentReviewerRole,
          'notes': notes.trim(),
          'next_review_date': nextReviewDate == null
              ? null
              : LeadReview.toDateString(nextReviewDate),
          'status': direct ? 'approved' : 'pending',
          if (direct) ...{
            'decided_by': user?.fullName ?? '',
            'decided_by_email': _me,
            'decided_at': now,
          },
        })
        .select()
        .single();
    final review = LeadReview.fromJson(Map<String, dynamic>.from(row));
    if (review.isApproved) {
      LeadReviewIndex.instance.record(review);
    } else {
      await _notifyApprovers(review);
      MyRequestsService.bump();
    }
    return review;
  }

  static String _leadLabel(String leadId) {
    final name = AppStore.instance.displayNameForLeadId(leadId);
    return name.startsWith('Lead #') ? name : '#$leadId $name';
  }

  static String _short(String s) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length > 140 ? '${t.substring(0, 140)}…' : t;
  }

  /// Tells the executive's RM, Head and Management (bell + phone).
  static Future<void> _notifyApprovers(LeadReview r) async {
    final audiences = {
      for (final step in ApprovalChain.chainFor(r.reviewedByEmail))
        ApprovalChain.audienceFor(step),
    };
    for (final a in audiences) {
      try {
        await NotificationsService.create(
          audience: a,
          type: 'pending_approval',
          title: 'Property review to approve',
          message: '${r.reviewedBy} reviewed ${_leadLabel(r.leadId)}: '
              '"${_short(r.notes)}"',
          leadId: r.leadId,
          referenceId: r.id,
        );
      } catch (_) {
        // The review is saved; it still shows in Approvals.
      }
    }
  }

  /// The signed-in executive's own reviews still waiting for approval.
  static Future<List<LeadReview>> myPending() async {
    final me = _me;
    if (me.isEmpty) return const [];
    try {
      final rows = await _db
          .from(_table)
          .select()
          .eq('status', 'pending')
          .eq('reviewed_by_email', me)
          .order('reviewed_at', ascending: false);
      return [
        for (final r in rows as List)
          LeadReview.fromJson(Map<String, dynamic>.from(r)),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Executives' reviews waiting on the signed-in user, newest first.
  static Future<List<LeadReview>> pendingForMe() async {
    if (!canReview) return const [];
    try {
      final rows = await _db
          .from(_table)
          .select()
          .eq('status', 'pending')
          .order('reviewed_at', ascending: false)
          .limit(500);
      return [
        for (final r in rows as List)
          if (canDecide(LeadReview.fromJson(Map<String, dynamic>.from(r))))
            LeadReview.fromJson(Map<String, dynamic>.from(r)),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Approves or rejects an executive's review and tells them.
  static Future<LeadReview> decide(
    LeadReview r, {
    required bool approve,
    String reason = '',
  }) async {
    if (!canDecide(r)) {
      throw Exception('This review is not waiting on you.');
    }
    final user = AuthService.instance.currentUser;
    final rows = await _db
        .from(_table)
        .update({
          'status': approve ? 'approved' : 'rejected',
          'decided_by': user?.fullName ?? '',
          'decided_by_email': _me,
          'decided_at': DateTime.now().toUtc().toIso8601String(),
          'reject_reason': approve ? '' : reason.trim(),
        })
        .eq('id', r.id)
        .eq('status', 'pending')
        .select();
    if ((rows as List).isEmpty) {
      throw Exception('Already decided by someone else.');
    }
    final updated = LeadReview.fromJson(Map<String, dynamic>.from(rows.first));
    if (updated.isApproved) LeadReviewIndex.instance.record(updated);
    final to = r.reviewedByEmail.trim().toLowerCase();
    try {
      await NotificationsService.create(
        audience: to.isEmpty ? 'employee' : to,
        type: approve ? 'verification' : 'alert',
        title: approve
            ? 'Your property review was approved'
            : 'Your property review was rejected',
        message: approve
            ? '${user?.fullName ?? 'Your manager'} approved your review of '
                '${_leadLabel(r.leadId)}.'
            : '${user?.fullName ?? 'Your manager'} rejected your review of '
                '${_leadLabel(r.leadId)}: ${reason.trim()}',
        leadId: r.leadId,
        referenceId: r.id,
      );
    } catch (_) {}
    return updated;
  }
}

/// Latest review per lead, loaded in one query, so list screens can filter
/// by review status (reviewed / overdue / due this week …) without a request
/// per lead. RLS limits it to leads the user can see. Listeners are notified
/// when it (re)loads or a new review is recorded.
class LeadReviewIndex extends ChangeNotifier {
  LeadReviewIndex._();
  static final LeadReviewIndex instance = LeadReviewIndex._();

  Map<String, LeadReview> _latest = const {};
  bool _loaded = false;
  Future<void>? _inFlight;
  DateTime? _loadedAt;

  bool get isLoaded => _loaded;

  LeadReview? latestFor(String leadId) => _latest[leadId.trim()];

  /// Loads once, then at most every 2 minutes, unless [force].
  Future<void> ensureLoaded({bool force = false}) {
    final fresh = _loadedAt != null &&
        DateTime.now().difference(_loadedAt!) < const Duration(minutes: 2);
    if (!force && _loaded && fresh) return Future.value();
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  Future<void> _load() async {
    try {
      // Only approved reviews count (an executive's waits for approval).
      final rows = await Supabase.instance.client
          .from('lead_reviews')
          .select()
          .eq('status', 'approved')
          .order('reviewed_at', ascending: false)
          .limit(10000);
      final next = <String, LeadReview>{};
      for (final r in rows as List) {
        final review = LeadReview.fromJson(Map<String, dynamic>.from(r));
        // Rows arrive newest first, so the first one per lead is its latest.
        next.putIfAbsent(review.leadId, () => review);
      }
      _latest = next;
      _loaded = true;
      _loadedAt = DateTime.now();
      notifyListeners();
    } catch (e) {
      debugPrint('[reviews] could not load review index: $e');
    }
  }

  /// Replaces the index contents directly — tests only.
  @visibleForTesting
  void debugSeed(Iterable<LeadReview> reviews) {
    _latest = {for (final r in reviews) r.leadId: r};
    _loaded = true;
    _loadedAt = DateTime.now();
    notifyListeners();
  }

  /// Applies a review just saved on this device without a reload.
  void record(LeadReview review) {
    if (!review.isApproved) return;
    final current = _latest[review.leadId];
    if (current != null && current.reviewedAt.isAfter(review.reviewedAt)) {
      return;
    }
    _latest = {..._latest, review.leadId: review};
    notifyListeners();
  }
}
