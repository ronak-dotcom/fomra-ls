import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/competitor_project.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/utils/competitor_reports.dart';

final now = DateTime(2026, 11, 29);

CompetitorProject p(String id, String village, String builder, double? price,
        {CompetitorType type = CompetitorType.layout,
        CompetitorStage stage = CompetitorStage.ongoing,
        int? plots, int? sold, int? left, DateTime? launch, double? lat, double? lng,
        DateTime? checked}) =>
    CompetitorProject(
      id: id, code: id, name: 'P$id', village: village, builder: builder,
      negotiatedPrice: price, type: type, stage: stage, lat: lat, lng: lng,
      lastCheckedAt: checked ?? DateTime(2026, 11, 12),
      phases: [CompetitorPhase(plots: plots, sold: sold, available: left, launchDate: launch)],
    );

CompetitorCheck check(DateTime at, double price, {int? sold, String by = 'Devaraj'}) =>
    CompetitorCheck(checkedAt: at, negotiatedPrice: price, sold: sold, checkedByName: by);

void main() {
  final all = [
    p('1', 'Serapanenchery', 'Adityaram', 3500, plots: 155, sold: 132, left: 23, launch: DateTime(2026, 9, 1)),
    p('2', 'Serapanenchery', 'Urbando', 3500, stage: CompetitorStage.upcoming, plots: 60, sold: 50, left: 10),
    p('3', 'serapanenchery', 'Madras City', 2100, plots: 84, sold: 30, left: 54, launch: DateTime(2026, 1, 1)),
    p('4', 'Manimangalam', 'GTK Foundations', 2450, stage: CompetitorStage.completed, plots: 282, sold: 282, left: 0),
    p('5', 'Manimangalam', 'gtk foundations', 2650, plots: 116, sold: 90, left: 27),
    p('6', 'Manimangalam', 'GTK Foundations', 9000, type: CompetitorType.villa),
    p('7', '', '', null),
  ];

  test('area price: one row per village, prices from plotted layouts only', () {
    final r = areaPriceReport(all, now: now);
    final rows = r.sections.first.rows;
    expect(rows.map((x) => x.first), ['Serapanenchery', 'Manimangalam', 'Not known']);
    final sera = rows.first;
    // Village, Projects, Selling now, Lowest, Median, Highest, Sold/mo, Plots, Left, Sold %
    expect(sera.sublist(0, 6), ['Serapanenchery', '3', '3', '2,100', '3,500', '3,500']);
    expect(sera[7], '299');
    expect(sera[8], '87');
    expect(sera[9], '71%');
    final mani = rows[1];
    expect(mani[3], '2,450'); // the villa's 9,000 is left out
    expect(mani[5], '2,650');
    expect(r.sections[1].rowKeys.length, all.length);
    expect(r.summary.firstWhere((s) => s.label == 'Plots left').value, '114');
  });

  test('builder: spellings merged, % sold and price range', () {
    final r = builderReport(all, now: now);
    final gtk = r.sections.first.rows.first;
    expect(gtk[0], 'GTK Foundations');
    expect(gtk[1], '3');
    expect(gtk[3], '398'); // plots
    expect(gtk[5], '93%');
    expect(gtk[7], '2,450–2,650');
    expect(gtk[9], 'Manimangalam');
  });

  test('lead comparison: nearby projects with the suggested price', () {
    final lead = LandLead(
      leadId: '135', inputSource: InputSource.broker, location: '',
      gpsCoordinates: '12.858079, 79.981719', village: 'Serapanenchery', taluk: '',
      district: '', pincode: '', surveyNumber: '', landExtent: '1.05 acres',
      ownerName: '', contactDetails: '', landType: LandType.other, roadWidth: '',
      accessDetails: '', notes: '', addedOn: DateTime(2026, 1, 1));
    final r = leadComparisonReport(lead, all, radiusKm: 5, now: now);
    expect(r.sections.single.rows.length, 3); // same village
    expect(r.summary.map((s) => s.label), contains('Suggested ₹/sq ft'));
    expect(r.sections.single.rowKeys, ['1', '2', '3']..sort());
  });

  test('price change: up, down, same and not checked', () {
    final range = DateTimeRange(start: DateTime(2026, 9, 1), end: DateTime(2026, 11, 29));
    final checks = {
      '1': [check(DateTime(2026, 8, 1), 3300, sold: 100), check(DateTime(2026, 11, 18), 3500, sold: 132)],
      '3': [check(DateTime(2026, 9, 10), 2200), check(DateTime(2026, 11, 12), 2100, by: 'Saurabh')],
      '5': [check(DateTime(2026, 11, 12), 2650)],
      '4': [check(DateTime(2026, 3, 1), 2450)],
    };
    final r = priceChangeReport(all, checks, range, now: now);
    final changed = r.sections[0];
    expect(changed.rowKeys, ['1', '3']);
    expect(changed.rows[0].sublist(4, 10), ['3,300', '3,500', '▲ 200', '+6.1%', '100', '132']);
    expect(changed.rows[1][6], '▼ 100');
    expect(changed.rows[1][10], 'Saurabh');
    expect(r.sections[1].rowKeys, ['5']);
    expect(r.sections[2].rowKeys.toSet(), {'2', '4', '6', '7'});
    expect(r.summary.firstWhere((s) => s.label == 'Went up').value, '1');
    expect(r.summary.firstWhere((s) => s.label == 'Went down').value, '1');
  });
}
