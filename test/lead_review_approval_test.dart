import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/lead_review.dart';
import 'package:fomra_ls/services/lead_review_service.dart';

LeadReview r(String id, DateTime at, ReviewStatus s, {String lead = '135'}) =>
    LeadReview(
      id: id,
      leadId: lead,
      reviewedAt: at,
      reviewedBy: 'Mani',
      reviewedByEmail: 'mani@fomrahousing.in',
      status: s,
    );

void main() {
  test('status read from the row; old rows count as approved', () {
    final old = LeadReview.fromJson({
      'id': 1, 'lead_id': '36', 'reviewed_at': '2026-11-18T01:03:21Z',
    });
    expect(old.isApproved, isTrue);
    final pending = LeadReview.fromJson({
      'id': 2, 'lead_id': '36', 'reviewed_at': '2026-11-30T05:00:00Z',
      'status': 'pending', 'reviewed_by_email': 'Mani@FomraHousing.in',
    });
    expect(pending.isPending, isTrue);
    final rejected = LeadReview.fromJson({
      'id': 3, 'lead_id': '36', 'reviewed_at': '2026-11-30T05:00:00Z',
      'status': 'rejected', 'decided_by': 'Management',
      'decided_at': '2026-11-30T06:00:00Z', 'reject_reason': 'Visit the site first',
    });
    expect(rejected.isRejected, isTrue);
    expect(rejected.rejectReason, 'Visit the site first');
    expect(rejected.decidedLabel, isNotNull);
  });

  test('only approved reviews count as the latest review', () {
    final list = [
      r('p', DateTime(2026, 11, 30), ReviewStatus.pending),
      r('x', DateTime(2026, 11, 29), ReviewStatus.rejected),
      r('a', DateTime(2026, 11, 12), ReviewStatus.approved),
    ];
    expect(LeadReview.latestApproved(list)!.id, 'a');
    expect(LeadReview.latestApproved(list.take(2)), isNull);
  });

  test('approved by someone else is shown as such', () {
    final t = DateTime(2026, 11, 30);
    final approvedByMgmt = LeadReview(
      id: 'a', leadId: '1', reviewedAt: t, reviewedByEmail: 'mani@x.in',
      status: ReviewStatus.approved, decidedByEmail: 'management@x.in');
    final ownApproval = LeadReview(
      id: 'b', leadId: '1', reviewedAt: t, reviewedByEmail: 'mgr@x.in',
      status: ReviewStatus.approved, decidedByEmail: 'mgr@x.in');
    expect(approvedByMgmt.wasApprovedByOther, isTrue);
    expect(ownApproval.wasApprovedByOther, isFalse);
  });

  test('the review index ignores reviews waiting for approval', () {
    final index = LeadReviewIndex.instance;
    index.debugSeed([r('a', DateTime(2026, 11, 12), ReviewStatus.approved)]);
    index.record(r('p', DateTime(2026, 11, 30), ReviewStatus.pending));
    expect(index.latestFor('135')!.id, 'a');
    index.record(r('n', DateTime(2026, 11, 30), ReviewStatus.approved));
    expect(index.latestFor('135')!.id, 'n');
  });
}
