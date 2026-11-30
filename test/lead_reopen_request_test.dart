import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/models/lead_reopen_request.dart';

void main() {
  test('reads a reopen request row', () {
    final r = LeadReopenRequest.fromJson({
      'id': 'abc',
      'lead_id': ' 20 ',
      'target_status': 'prospectMeetingCompleted',
      'reason': 'Dropped by mistake',
      'requested_by_name': 'Saurabh',
      'requested_by_email': 'Saurabh@FomraHousing.in',
      'requested_at': '2026-11-30T05:30:00Z',
    });
    expect(r.leadId, '20');
    expect(r.targetStatus, LeadStatus.prospectMeetingCompleted);
    expect(r.requestedByEmail, 'saurabh@fomrahousing.in');
    expect(r.isPending, isTrue);
    expect(r.isRejected, isFalse);
  });

  test('a rejected request keeps who and why', () {
    final r = LeadReopenRequest.fromJson({
      'id': 'x', 'lead_id': '20', 'target_status': 'nonsense',
      'requested_at': '2026-11-30T05:30:00Z', 'status': 'rejected',
      'decided_by': 'Management', 'reject_reason': 'Owner sold it',
      'decided_at': '2026-11-30T06:00:00Z',
    });
    expect(r.isRejected, isTrue);
    expect(r.rejectReason, 'Owner sold it');
    // An unknown stage falls back to the first active one.
    expect(r.targetStatus, LeadStatus.prospectMeetingPending);
  });
}
