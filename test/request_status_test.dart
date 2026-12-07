import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/app_notification.dart';
import 'package:fomra_ls/utils/request_status.dart';

AppNotification _n(String title,
        {DateTime? resolvedAt, String? outcome, String? by}) =>
    AppNotification(
      id: title,
      title: title,
      message: '',
      time: DateTime(2026, 12, 5),
      type: NotificationType.pendingApproval,
      leadId: '126',
      resolvedAt: resolvedAt,
      outcome: outcome,
      resolvedBy: by,
    );

void main() {
  test('a request still waiting, however often opened', () {
    final n = _n('Lead info change request · Lead 126')..isRead = true;
    expect(RequestStatus.of(n), RequestState.waiting);
    expect(RequestStatus.label(n), 'Waiting for approval');
  });

  test('decided: who and when', () {
    final n = _n('Lead rename request · Lead 169',
        resolvedAt: DateTime(2026, 12, 7, 14, 5),
        outcome: 'approved',
        by: 'Management');
    expect(RequestStatus.of(n), RequestState.approved);
    expect(RequestStatus.label(n), 'Approved by Management · 7 Dec, 2:05 PM');
    final r = _n('Drop request · Owner not responding',
        resolvedAt: DateTime(2026, 12, 7, 9), outcome: 'rejected');
    expect(RequestStatus.label(r), startsWith('Rejected · 7 Dec'));
  });

  test('resolved with no outcome (lead dropped) is closed', () {
    final n = _n('Drop request · Price high', resolvedAt: DateTime(2026, 12, 1));
    expect(RequestStatus.of(n), RequestState.closed);
  });

  test('results and other notices', () {
    final result = _n('Lead info change approved · Lead 126');
    expect(RequestStatus.isRequest(result), isFalse);
    expect(RequestStatus.isResult(result), isTrue);
    expect(RequestStatus.isApproval(_n('Lead reopened')), isTrue);
    expect(RequestStatus.isApproval(_n('Your property review was rejected')),
        isTrue);
    expect(RequestStatus.of(_n('Pending Lead')), isNull);
    expect(RequestStatus.isApproval(_n('Pending Approval · Legal')), isFalse);
    expect(RequestStatus.label(_n('SLA Breach · First Call')), '');
  });
}
