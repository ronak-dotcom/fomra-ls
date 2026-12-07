import 'package:flutter_test/flutter_test.dart';

import 'package:fomra_ls/analytics/business_module_metrics.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/models/land_lead_meeting.dart';

final _now = DateTime(2026, 7, 15, 12);

LandLead _lead({
  required String id,
  LeadStatus status = LeadStatus.negotiation,
  Duration addedAgo = const Duration(days: 400),
}) =>
    LandLead(
      leadId: id,
      inputSource: InputSource.broker,
      location: 'loc',
      gpsCoordinates: '',
      village: 'v',
      taluk: 't',
      district: 'd',
      pincode: '600001',
      surveyNumber: '1/1',
      landExtent: '1 acre',
      ownerName: 'owner',
      contactDetails: '9000000000',
      landType: LandType.agricultural,
      roadWidth: '20',
      accessDetails: '',
      notes: '',
      addedOn: _now.subtract(addedAgo),
      status: status,
    );

LandLeadMeeting _meeting(String leadId, Duration fromNow,
        {String who = MeetingAttendeeTypes.landOwner}) =>
    LandLeadMeeting(
      id: '$leadId-${fromNow.inDays}-$who',
      leadId: leadId,
      metAt: _now.add(fromNow),
      duration: '30m',
      notes: '',
      loggedByName: 'exec',
      createdAt: _now,
      attendeeTypes: [who],
    );

List<String> _select(List<LandLead> leads, List<LandLeadMeeting> meetings) =>
    NoFutureActivityAnalytics.select(leads, meetings, now: _now)
        .map((l) => l.leadId)
        .toList();

void main() {
  group('NoFutureActivityAnalytics.select', () {
    test('a lead with no owner meeting yet is not listed', () {
      // Its next step is the owner meeting itself.
      expect(_select([_lead(id: 'A')], const []), isEmpty);
    });

    test('only relatives / others met: not listed', () {
      final lead = _lead(id: 'A');
      final family = _meeting('A', const Duration(days: -90), who: 'Relative');
      expect(_select([lead], [family]), isEmpty);
    });

    test('agreement holder met long ago and nothing since: listed', () {
      final lead = _lead(id: 'A');
      final poa = _meeting('A', const Duration(days: -90),
          who: MeetingAttendeeTypes.agreementHolder);
      expect(_select([lead], [poa]), ['A']);
    });

    test('owner met long ago, a later relative meeting is recent: not listed',
        () {
      final lead = _lead(id: 'A');
      final meetings = [
        _meeting('A', const Duration(days: -120)),
        _meeting('A', const Duration(days: -5), who: 'Relative'),
      ];
      expect(_select([lead], meetings), isEmpty);
    });

    test('does not flag a lead with a meeting scheduled ahead', () {
      final lead = _lead(id: 'A');
      final upcoming = _meeting('A', const Duration(days: 3));
      expect(_select([lead], [upcoming]), isEmpty);
    });

    test('does not flag a lead whose last meeting is inside the window', () {
      final lead = _lead(id: 'A');
      final recent = _meeting('A', const Duration(days: -10));
      expect(_select([lead], [recent]), isEmpty);
    });

    test('flags a lead whose last meeting is older than 60 days', () {
      final lead = _lead(id: 'A');
      final stale = _meeting('A', const Duration(days: -61));
      expect(_select([lead], [stale]), ['A']);
    });

    test('an upcoming meeting rescues a lead with a stale past one', () {
      final lead = _lead(id: 'A');
      final meetings = [
        _meeting('A', const Duration(days: -90)),
        _meeting('A', const Duration(days: 2)),
      ];
      expect(_select([lead], meetings), isEmpty);
    });

    test('excludes dropped and signed leads', () {
      final leads = [
        _lead(id: 'DROPPED', status: LeadStatus.dropped),
        _lead(id: 'SIGNED', status: LeadStatus.signed),
        _lead(id: 'ACTIVE'),
      ];
      final meetings = [
        for (final id in ['DROPPED', 'SIGNED', 'ACTIVE'])
          _meeting(id, const Duration(days: -90)),
      ];
      expect(_select(leads, meetings), ['ACTIVE']);
    });

    test("another lead's meetings do not rescue this one", () {
      final leads = [_lead(id: 'A'), _lead(id: 'B')];
      final meetings = [
        _meeting('A', const Duration(days: -90)),
        _meeting('B', const Duration(days: 5)),
      ];
      expect(_select(leads, meetings), ['A']);
    });
  });
}
