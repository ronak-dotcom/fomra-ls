import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/app_notification.dart';
import 'package:fomra_ls/services/land_lead_site_visit_service.dart';
import 'package:fomra_ls/services/lead_drop_approval_service.dart';
import 'package:fomra_ls/widgets/portal_home_sections.dart';

void main() {
  test('a drop request is recognised and never treated as a visit', () async {
    final n = AppNotification(
      id: 'n1',
      title: 'Drop request · Owner Related Issues',
      message: 'Requested by: Devaraj',
      time: DateTime(2026, 12, 1),
      type: NotificationType.pendingApproval,
      leadId: '10',
      referenceId: '10',
    );
    expect(LeadDropApprovalService.isDropRequest(n), isTrue);
    // "10" is the lead number, not a visit id: no database lookup, no visit.
    expect(
        await LandLeadSiteVisitService.visitIdFor(
            referenceId: n.referenceId, leadId: n.leadId),
        isNull);
  });

  testWidgets('Home header refresh button calls back', (t) async {
    var refreshed = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PortalWelcomeHeader(
            greeting: 'Good afternoon',
            dateLabel: 'Tue 1 Dec',
            totalLeads: 10,
            activeLeads: 6,
            thirdLabel: 'Waiting for your approval',
            thirdValue: 2,
            thirdIcon: Icons.approval_outlined,
            onRefresh: () async => refreshed++,
          ),
        ),
      ),
    ));
    await t.tap(find.byKey(const ValueKey('home-refresh')));
    await t.pump();
    expect(refreshed, 1);
  });
}
