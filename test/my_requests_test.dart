import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/my_request.dart';
import 'package:fomra_ls/services/my_requests_service.dart';
import 'package:fomra_ls/utils/request_status.dart';

void main() {
  test('info change waiting for Management', () {
    final r = MyRequestsService.fromChangeRow({
      'lead_id': '126',
      'status': 'pending',
      'created_at': '2026-12-05T04:59:46Z',
      'changes': {
        'broker_name': {'label': 'Broker Name', 'old': 'Rajesh', 'new': 'Sathiya'},
        'broker_contact': {'label': 'Broker Number', 'old': '', 'new': '9952091388'},
      },
    })!;
    expect(r.kind, MyRequestKind.infoChange);
    expect(r.state, RequestState.waiting);
    expect(r.statusLabel, 'Waiting for Management');
    expect(r.summary,
        'Broker Name: Rajesh → Sathiya\nBroker Number: (blank) → 9952091388');
    expect(r.sentLabel(DateTime(2026, 12, 7, 15)), 'Sent 5 Dec');
  });

  test('rename approved / rejected with reason / replaced', () {
    final ok = MyRequestsService.fromRenameRow({
      'lead_id': '169',
      'status': 'approved',
      'previous_name': 'Kalyanakuppam 9.75 Acre',
      'requested_name': 'Kalyanakuppam 9.75 Acre - Med Sathiya',
      'reviewed_by_name': 'Management',
      'reviewed_at': '2026-12-07T08:30:00Z',
      'created_at': '2026-12-04T06:00:00Z',
    })!;
    expect(ok.state, RequestState.approved);
    expect(ok.statusLabel, startsWith('Approved by Management · 7 Dec'));
    expect(ok.summary,
        '"Kalyanakuppam 9.75 Acre" → "Kalyanakuppam 9.75 Acre - Med Sathiya"');

    final no = MyRequestsService.fromRenameRow({
      'lead_id': '89',
      'status': 'rejected',
      'reviewed_by_name': 'Management',
      'rejection_reason': 'Use the village name',
      'created_at': '2026-11-02T06:00:00Z',
    })!;
    expect(no.state, RequestState.rejected);
    expect(no.reason, 'Use the village name');

    final replaced = MyRequestsService.fromRenameRow({
      'lead_id': '169',
      'status': 'rejected',
      'reviewed_by_name': 'System',
      'rejection_reason': 'Replaced by a newer request',
      'created_at': '2026-12-04T06:00:00Z',
    })!;
    expect(replaced.state, RequestState.closed);
    expect(replaced.decidedBy, '');
  });

  test('drop request notice: waiting with Management, then decided', () {
    final waiting = MyRequestsService.fromDropNotice({
      'title': 'Drop request · Land Owner - Not Responding',
      'lead_id': '13',
      'audience': 'management',
      'created_at': '2026-12-04T07:21:00Z',
    })!;
    expect(waiting.state, RequestState.waiting);
    expect(waiting.summary, 'Land Owner - Not Responding');
    expect(waiting.statusLabel, 'Waiting for Management');

    final closed = MyRequestsService.fromDropNotice({
      'title': 'Drop request · Price high',
      'lead_id': '20',
      'audience': 'management',
      'created_at': '2026-12-01T07:21:00Z',
      'resolved_at': '2026-12-02T07:21:00Z',
    })!;
    expect(closed.state, RequestState.closed);
    expect(MyRequestsService.fromDropNotice({'title': 'Pending Lead'}), isNull);
  });

  test('a site visit with no approval is not a request', () {
    expect(MyRequestsService.fromVisitRow({'lead_id': '1'}), isNull);
    final v = MyRequestsService.fromVisitRow({
      'lead_id': '126',
      'approval_status': 'pending',
      'approval_level': 'management',
      'created_at': '2026-11-19T03:55:00Z',
    })!;
    expect(v.statusLabel, 'Waiting for Management');
  });

  test('waiting first (longest wait on top), then latest decision', () {
    MyRequest r(String id, RequestState s, DateTime sent, [DateTime? at]) =>
        MyRequest(
            kind: MyRequestKind.rename,
            leadId: id,
            summary: '',
            sentAt: sent,
            state: s,
            decidedAt: at);
    final list = [
      r('a', RequestState.approved, DateTime(2026, 12, 1), DateTime(2026, 12, 2)),
      r('b', RequestState.waiting, DateTime(2026, 12, 6)),
      r('c', RequestState.rejected, DateTime(2026, 12, 3), DateTime(2026, 12, 6)),
      r('d', RequestState.waiting, DateTime(2026, 11, 2)),
    ]..sort(MyRequest.compare);
    expect(list.map((x) => x.leadId), ['d', 'b', 'c', 'a']);
  });

  test('kept: waiting, recent decisions, rejected reviews; not approved reviews',
      () {
    final since = DateTime(2026, 11, 7);
    MyRequest r(MyRequestKind k, RequestState s, DateTime sent) => MyRequest(
        kind: k, leadId: '1', summary: '', sentAt: sent, state: s, decidedAt: sent);
    expect(MyRequestsService.keep(
        r(MyRequestKind.rename, RequestState.waiting, DateTime(2026, 10, 1)), since), isTrue);
    expect(MyRequestsService.keep(
        r(MyRequestKind.rename, RequestState.approved, DateTime(2026, 10, 1)), since), isFalse);
    expect(MyRequestsService.keep(
        r(MyRequestKind.drop, RequestState.rejected, DateTime(2026, 12, 1)), since), isTrue);
    expect(MyRequestsService.keep(
        r(MyRequestKind.review, RequestState.approved, DateTime(2026, 12, 1)), since), isFalse);
    expect(MyRequestsService.keep(
        r(MyRequestKind.review, RequestState.rejected, DateTime(2026, 12, 1)), since), isTrue);
  });
}
