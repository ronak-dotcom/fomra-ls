import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/models/lead_review.dart';
import 'package:fomra_ls/widgets/property_review_summary.dart';

LandLead _lead(String id, String by,
        {LeadStatus status = LeadStatus.prospectMeetingCompleted}) =>
    LandLead(
      leadId: id,
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '',
      village: 'V',
      taluk: '',
      district: '',
      pincode: '',
      surveyNumber: '',
      landExtent: '1 acre',
      ownerName: '',
      contactDetails: '',
      landType: LandType.agricultural,
      roadWidth: '',
      accessDetails: '',
      notes: '',
      addedOn: DateTime(2026, 11, 1),
      createdByName: by,
      status: status,
    );

void main() {
  final now = DateTime(2026, 12, 9, 10);
  LeadReview rev(String id, DateTime? next) => LeadReview(
        id: 'r$id',
        leadId: id,
        reviewedAt: DateTime(2026, 12, 1),
        nextReviewDate: next,
      );

  test('each executive: overdue, today, next 7 days, never reviewed', () {
    final leads = [
      _lead('1', 'Saurabh'),
      _lead('2', 'Saurabh'),
      _lead('3', 'Saurabh'),
      _lead('4', 'Devaraj'),
      _lead('5', 'Devaraj'),
      _lead('6', 'Devaraj'),
      _lead('7', 'Devaraj', status: LeadStatus.dropped), // closed: left out
      _lead('8', 'Devaraj'),
    ];
    final reviews = {
      '1': rev('1', DateTime(2026, 12, 5)), // overdue
      '2': rev('2', DateTime(2026, 12, 9)), // today
      '3': rev('3', DateTime(2026, 12, 12)), // next 7 days
      '4': rev('4', DateTime(2026, 12, 1)), // overdue
      '5': rev('5', DateTime(2026, 12, 2)), // overdue
      '6': rev('6', DateTime(2026, 12, 30)), // later: not shown
      '7': rev('7', DateTime(2026, 12, 1)),
      // 8: never reviewed
    };
    final rows = ExecutiveReviewRow.of(leads, (id) => reviews[id], now: now);
    // Most overdue first.
    expect(rows.map((r) => r.executive), ['Devaraj', 'Saurabh']);
    final dev = rows.first;
    expect(dev.overdue.map((l) => l.leadId), ['4', '5']);
    expect(dev.today, isEmpty);
    expect(dev.next7, isEmpty);
    expect(dev.never.map((l) => l.leadId), ['8']);
    final sau = rows.last;
    expect(sau.overdue.map((l) => l.leadId), ['1']);
    expect(sau.today.map((l) => l.leadId), ['2']);
    expect(sau.next7.map((l) => l.leadId), ['3']);
  });
}
