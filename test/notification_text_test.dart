import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/app_notification.dart';
import 'package:fomra_ls/services/lead_drop_approval_service.dart';
import 'package:fomra_ls/utils/notification_text.dart';

AppNotification _n({
  String title = 'Drop request · Price / Budget Mismatch',
  String message = 'Requested by: Devaraj\n'
      'Requested by email: devaraj@fomrahousing.in\n'
      'Level: management\n'
      'Notes: Not valuable',
  String? leadId = '26',
  bool isRead = false,
  DateTime? resolvedAt,
}) =>
    AppNotification(
      id: 'n1',
      title: title,
      message: message,
      time: DateTime(2026, 12, 4, 12, 51),
      type: NotificationType.pendingApproval,
      leadId: leadId,
      isRead: isRead,
      resolvedAt: resolvedAt,
    );

String _names(String id) =>
    id == '26' ? 'Kannivakkam- 200000 Sqft JV' : 'Lead #$id';

void main() {
  test('a drop request shows the name, not the email ID or level', () {
    expect(NotificationText.message(_n()),
        'Requested by: Devaraj\nNotes: Not valuable');
  });

  test('any "label: email" line is hidden (monthly target Employee ID)', () {
    final n = _n(
      title: 'Monthly target · Devaraj · December 2026',
      message: 'Submitted by: Devaraj\n'
          'Employee ID: devaraj@fomrahousing.in\n'
          'Designation: Executive',
      leadId: null,
    );
    expect(NotificationText.message(n),
        'Submitted by: Devaraj\nDesignation: Executive');
    expect(NotificationText.lead(n, _names), '');
  });

  test('lead names with @ in them stay', () {
    final n = _n(
        title: 'Reminder · Meeting pending',
        message: 'Schedule or complete meeting for Vattambakkam@5Acr.');
    expect(NotificationText.message(n),
        'Schedule or complete meeting for Vattambakkam@5Acr.');
  });

  test('Lead # with the name, unless the notification already says it', () {
    expect(NotificationText.lead(_n(), _names),
        'Lead #26 · Kannivakkam- 200000 Sqft JV');
    final approved = _n(
        title: 'Drop request approved',
        message: 'Kannivakkam- 200000 Sqft JV was approved and marked as '
            'Dropped');
    expect(NotificationText.lead(approved, _names), 'Lead #26');
    // Not in this person's list: the number alone.
    expect(NotificationText.lead(_n(leadId: '99'), _names), 'Lead #99');
  });

  test('one line for the bell and the pop-up', () {
    expect(
      NotificationText.summary(_n(), _names),
      'Lead #26 · Kannivakkam- 200000 Sqft JV · Requested by: Devaraj · '
      'Notes: Not valuable',
    );
  });

  test('opening a drop request does not take it off Approvals', () {
    final opened = LeadDropApprovalService.toRequest(_n(isRead: true))!;
    expect(opened.isPending, isTrue);
    expect(opened.requestedByName, 'Devaraj');
    expect(opened.requestedByEmail, 'devaraj@fomrahousing.in');
    final decided = LeadDropApprovalService.toRequest(
        _n(isRead: true, resolvedAt: DateTime(2026, 12, 4, 12, 53)))!;
    expect(decided.isPending, isFalse);
  });

  test('resolved_at is read from the row', () {
    final n = AppNotification.fromRow({
      'id': 'x',
      'title': 'Drop request · Other',
      'message': '',
      'created_at': '2026-12-04T07:21:05Z',
      'type': 'pending_approval',
      'is_read': true,
      'resolved_at': null,
    });
    expect(n.resolvedAt, isNull);
    final r = AppNotification.fromRow({
      'id': 'x',
      'title': 'Drop request · Other',
      'message': '',
      'created_at': '2026-12-04T07:21:05Z',
      'type': 'pending_approval',
      'is_read': true,
      'resolved_at': '2026-12-04T07:23:50Z',
    });
    expect(r.resolvedAt, DateTime.utc(2026, 12, 4, 7, 23, 50).toLocal());
  });
}
