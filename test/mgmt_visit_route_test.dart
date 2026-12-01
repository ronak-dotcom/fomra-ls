import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/models/mgmt_visit_plan.dart';
import 'package:fomra_ls/utils/mgmt_visit_route.dart';
import 'package:latlong2/latlong.dart';

LandLead _lead(String id, LeadStatus s, {int daysAgo = 10}) => LandLead(
      leadId: id,
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '',
      village: 'V',
      taluk: '',
      district: 'D',
      pincode: '',
      surveyNumber: '',
      landExtent: '',
      ownerName: '',
      contactDetails: '',
      landType: LandType.other,
      roadWidth: '',
      accessDetails: '',
      notes: '',
      addedOn: DateTime(2026, 12, 1).subtract(Duration(days: daysAgo)),
      createdByName: 'Saurabh',
      status: s,
    );

MgmtVisitStop _stop(String id, double? lat, double? lng) =>
    MgmtVisitStop(planId: 'p', leadId: id, lat: lat, lng: lng);

void main() {
  test('due: not dropped, no management visit; furthest along, On Hold last',
      () {
    final due = dueForManagementVisit([
      _lead('1', LeadStatus.prospectMeetingPending, daysAgo: 50),
      _lead('2', LeadStatus.legal),
      _lead('3', LeadStatus.dropped),
      _lead('4', LeadStatus.negotiation),
      _lead('5', LeadStatus.legal, daysAgo: 30),
      _lead('6', LeadStatus.onHold),
    ], {'4'});
    expect(due.map((l) => l.leadId), ['5', '2', '1', '6']);
  });

  test('route: from one end, nearest next; no-pin stops last', () {
    // Four stops along a line (west → east) given out of order.
    final stops = [
      _stop('c', 12.9, 80.2),
      _stop('x', null, null),
      _stop('a', 12.9, 80.0),
      _stop('d', 12.9, 80.3),
      _stop('b', 12.9, 80.1),
    ];
    final order = routeOrder(stops, (s) => s.point).map((s) => s.leadId);
    final ids = order.toList();
    expect(ids.last, 'x');
    final line = ids.take(4).join();
    expect(line == 'abcd' || line == 'dcba', isTrue, reason: line);
  });

  test('route km is the straight-line sum', () {
    final km = routeKm(const [LatLng(12.9, 80.0), LatLng(12.9, 80.1)]);
    expect(km, closeTo(10.8, 0.3));
    expect(routeKm(const [LatLng(12.9, 80.0)]), 0);
  });

  test('Google Maps links: up to 10 stops each, parts join up', () {
    final pts = [for (var i = 0; i < 13; i++) LatLng(12.9, 80.0 + i / 100)];
    final links = googleMapsRoutes(pts);
    expect(links.length, 2);
    final first = links[0].toString().split('/dir/').last.split('/');
    final second = links[1].toString().split('/dir/').last.split('/');
    expect(first.length, 10);
    expect(second.first, first.last);
    expect(second.length, 4);
    expect(googleMapsRoutes(const []), isEmpty);
  });
}
