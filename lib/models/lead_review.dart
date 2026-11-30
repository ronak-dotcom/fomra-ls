import 'lead_follow_up.dart';

/// An executive's review waits for their RM / Head / Management; reviews by
/// RM / Head / Management are approved when saved.
enum ReviewStatus {
  pending('pending', 'Waiting for approval'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected');

  const ReviewStatus(this.key, this.label);
  final String key;
  final String label;

  static ReviewStatus from(String? key) =>
      values.firstWhere((s) => s.key == key, orElse: () => approved);
}

/// One review of a lead's property: who reviewed it, when, a note, when it is
/// due again, and (for an executive's review) whether it was approved.
class LeadReview {
  final String id;
  final String leadId;
  final DateTime reviewedAt;
  final String reviewedBy;
  final String reviewedByEmail;

  /// Management / Head / Reporting Manager — captured at review time.
  final String reviewerRole;
  final String notes;

  /// Date-only; null when no next review was scheduled.
  final DateTime? nextReviewDate;

  final ReviewStatus status;

  /// Who approved / rejected it, when, and why (rejected).
  final String decidedBy;
  final String decidedByEmail;
  final DateTime? decidedAt;
  final String rejectReason;

  const LeadReview({
    required this.id,
    required this.leadId,
    required this.reviewedAt,
    this.reviewedBy = '',
    this.reviewedByEmail = '',
    this.reviewerRole = '',
    this.notes = '',
    this.nextReviewDate,
    this.status = ReviewStatus.approved,
    this.decidedBy = '',
    this.decidedByEmail = '',
    this.decidedAt,
    this.rejectReason = '',
  });

  bool get isPending => status == ReviewStatus.pending;
  bool get isApproved => status == ReviewStatus.approved;
  bool get isRejected => status == ReviewStatus.rejected;

  /// Approved by someone other than the reviewer (an executive's review).
  bool get wasApprovedByOther =>
      isApproved &&
      decidedByEmail.isNotEmpty &&
      decidedByEmail != reviewedByEmail;

  String? get decidedLabel =>
      decidedAt == null ? null : LeadFollowUp.formatDateTime(decidedAt!);

  /// The latest approved review in [reviews] (newest first), or null.
  static LeadReview? latestApproved(Iterable<LeadReview> reviews) {
    for (final r in reviews) {
      if (r.isApproved) return r;
    }
    return null;
  }

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  /// Next review date has passed without a newer review.
  bool get isOverdue =>
      nextReviewDate != null && nextReviewDate!.isBefore(_today());

  /// Next review falls on today.
  bool get isDueToday =>
      nextReviewDate != null && !isOverdue && !nextReviewDate!.isAfter(_today());

  /// Days until the next review (negative once overdue); null if unscheduled.
  int? get daysUntilNext => nextReviewDate?.difference(_today()).inDays;

  String get reviewedLabel => LeadFollowUp.formatDateTime(reviewedAt);
  String? get nextReviewLabel =>
      nextReviewDate == null ? null : LeadFollowUp.formatDate(nextReviewDate!);

  /// "yyyy-mm-dd" for a Postgres DATE column.
  static String toDateString(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _parseDate(String? s) {
    final d = DateTime.tryParse(s ?? '');
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  factory LeadReview.fromJson(Map<String, dynamic> j) => LeadReview(
        id: j['id'].toString(),
        leadId: (j['lead_id'] as String? ?? '').trim(),
        reviewedAt:
            DateTime.tryParse(j['reviewed_at'] as String? ?? '')?.toLocal() ??
                DateTime.now(),
        reviewedBy: j['reviewed_by'] as String? ?? '',
        reviewedByEmail:
            (j['reviewed_by_email'] as String? ?? '').trim().toLowerCase(),
        reviewerRole: j['reviewer_role'] as String? ?? '',
        notes: j['notes'] as String? ?? '',
        nextReviewDate: _parseDate(j['next_review_date'] as String?),
        status: ReviewStatus.from(j['status'] as String?),
        decidedBy: j['decided_by'] as String? ?? '',
        decidedByEmail:
            (j['decided_by_email'] as String? ?? '').trim().toLowerCase(),
        decidedAt: DateTime.tryParse(j['decided_at'] as String? ?? '')?.toLocal(),
        rejectReason: j['reject_reason'] as String? ?? '',
      );
}

/// Review-based list filter (Land Workspace and every other lead list), based
/// on each lead's latest review.
enum ReviewFilter {
  reviewed,
  notReviewed,
  reviewedThisWeek,
  overdue,
  dueToday,
  dueThisWeek,
  upcoming,
  notScheduled,
}

extension ReviewFilterX on ReviewFilter {
  String get label => switch (this) {
        ReviewFilter.reviewed => 'Reviewed',
        ReviewFilter.notReviewed => 'Not reviewed',
        ReviewFilter.reviewedThisWeek => 'Reviewed this week',
        ReviewFilter.overdue => 'Review overdue',
        ReviewFilter.dueToday => 'Review due today',
        ReviewFilter.dueThisWeek => 'Review due this week',
        ReviewFilter.upcoming => 'Upcoming review',
        ReviewFilter.notScheduled => 'Reviewed, no next date',
      };

  /// Short form for filter chips.
  String get chipLabel => switch (this) {
        ReviewFilter.reviewed => 'Reviewed',
        ReviewFilter.notReviewed => 'Not reviewed',
        ReviewFilter.reviewedThisWeek => 'Reviewed this week',
        ReviewFilter.overdue => 'Overdue',
        ReviewFilter.dueToday => 'Due today',
        ReviewFilter.dueThisWeek => 'Due this week',
        ReviewFilter.upcoming => 'Upcoming',
        ReviewFilter.notScheduled => 'No next date',
      };

  /// Whether a lead whose latest review is [latest] (null = never reviewed)
  /// belongs in this filter, evaluated against [now].
  bool matches(LeadReview? latest, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    // Calendar week, Monday to Sunday.
    final weekStart = today.subtract(Duration(days: today.weekday - 1));
    final weekEnd = weekStart.add(const Duration(days: 7)); // exclusive
    final next = latest?.nextReviewDate;
    return switch (this) {
      ReviewFilter.reviewed => latest != null,
      ReviewFilter.notReviewed => latest == null,
      ReviewFilter.reviewedThisWeek => latest != null &&
          !latest.reviewedAt.isBefore(weekStart) &&
          latest.reviewedAt.isBefore(weekEnd),
      ReviewFilter.overdue => next != null && next.isBefore(today),
      ReviewFilter.dueToday => next != null && next == today,
      ReviewFilter.dueThisWeek =>
        next != null && !next.isBefore(today) && next.isBefore(weekEnd),
      ReviewFilter.upcoming => next != null && !next.isBefore(today),
      ReviewFilter.notScheduled => latest != null && next == null,
    };
  }
}
