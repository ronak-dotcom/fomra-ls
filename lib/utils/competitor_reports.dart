import 'package:flutter/material.dart' show DateTimeRange;
import 'package:intl/intl.dart';

import '../models/competitor_project.dart';
import '../models/land_lead.dart';
import '../services/report_catalog_service.dart';
import 'competitor_analysis.dart';
import 'lead_location_parser.dart';

/// The competitor reports (management): built from the projects, phases and
/// price checks, shown in the report viewer and downloaded as PDF / Excel.
enum CompetitorReport {
  areaPrice('Area price report', 'Competitor_Area_Prices',
      'Each village: projects, lowest / median / highest price, sales pace, plots left'),
  leadComparison('Lead comparison report', 'Competitor_Lead_Comparison',
      "A lead's nearby projects in the team's sheet layout, with the suggested price"),
  priceChange('Price change report', 'Competitor_Price_Changes',
      'Prices that went up or down between checks in a period'),
  builder('Builder report', 'Competitor_Builders',
      'Each builder: projects, plots, % sold, average price, where they build');

  const CompetitorReport(this.label, this.fileStem, this.description);
  final String label;
  final String fileStem;
  final String description;
}

final _d = DateFormat('d MMM yyyy');
String _n(num? v) => v == null ? '' : count(v);
String _pct(double? v) => v == null ? '' : '${(v * 100).round()}%';

String _key(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

List<double> _sorted(Iterable<double> v) => v.toList()..sort();

double? _median(List<double> sorted) =>
    sorted.isEmpty ? null : percentile(sorted, 0.5);

/// Plotted layouts with a price (what the price figures are taken from).
bool _priced(CompetitorProject p) =>
    p.type == CompetitorType.layout && p.dealPrice != null && p.dealPrice! > 0;

/// Groups by a name, keeping the first spelling seen ("Not known" when blank).
Map<String, List<CompetitorProject>> _groupBy(
  Iterable<CompetitorProject> all,
  String Function(CompetitorProject) nameOf,
) {
  final names = <String, String>{};
  final out = <String, List<CompetitorProject>>{};
  for (final p in all) {
    final raw = nameOf(p).trim();
    final k = raw.isEmpty ? '' : _key(raw);
    final name = names.putIfAbsent(k, () => raw.isEmpty ? 'Not known' : raw);
    (out[name] ??= []).add(p);
  }
  return out;
}

// ── Area price ────────────────────────────────────────────────────────────

ReportPreviewData areaPriceReport(List<CompetitorProject> all, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final groups = _groupBy(all, (p) => p.village);
  final rows = <List<String>>[];
  final order = groups.keys.toList()
    ..sort((a, b) => groups[b]!.length.compareTo(groups[a]!.length));
  var plotsLeft = 0;
  for (final village in order) {
    final ps = groups[village]!;
    final prices = _sorted([for (final p in ps) if (_priced(p)) p.dealPrice!]);
    final speeds = _sorted([
      for (final p in ps)
        if (plotsPerMonth(p, at) != null) plotsPerMonth(p, at)!,
    ]);
    final plots = ps.fold<int>(0, (a, p) => a + (p.totalPlots ?? 0));
    final sold = ps.fold<int>(0, (a, p) => a + (p.totalSold ?? 0));
    final left = ps.fold<int>(0, (a, p) => a + (p.totalAvailable ?? 0));
    plotsLeft += left;
    rows.add([
      village,
      '${ps.length}',
      '${ps.where((p) => p.stage == CompetitorStage.ongoing || p.stage == CompetitorStage.upcoming).length}',
      prices.isEmpty ? '' : _n(prices.first),
      prices.isEmpty ? '' : _n(_median(prices)),
      prices.isEmpty ? '' : _n(prices.last),
      speeds.isEmpty ? '' : _median(speeds)!.toStringAsFixed(1),
      _n(plots == 0 ? null : plots),
      _n(left == 0 && plots == 0 ? null : left),
      plots == 0 ? '' : _pct(sold / plots),
    ]);
  }

  final allPrices = _sorted([for (final p in all) if (_priced(p)) p.dealPrice!]);
  final projects = [...all]..sort((a, b) {
      final v = a.village.compareTo(b.village);
      return v != 0 ? v : (b.dealPrice ?? 0).compareTo(a.dealPrice ?? 0);
    });
  return ReportPreviewData(
    generatedAt: at,
    summary: [
      (label: 'Villages', value: '${groups.length}'),
      (label: 'Projects', value: '${all.length}'),
      (label: 'Median ₹/sq ft', value: allPrices.isEmpty ? '—' : count(_median(allPrices))),
      (label: 'Plots left', value: count(plotsLeft)),
    ],
    sections: [
      ReportPreviewSection(
        title: 'By village (prices from plotted layouts, negotiated else quoted)',
        headers: const [
          'Village', 'Projects', 'Selling now', 'Lowest ₹/sq ft', 'Median ₹/sq ft',
          'Highest ₹/sq ft', 'Sold / month', 'Plots', 'Left', 'Sold %',
        ],
        rows: rows,
        emptyMessage: 'No competitor projects yet.',
      ),
      ReportPreviewSection(
        title: 'All projects',
        headers: const [
          'Code', 'Project', 'Builder', 'Village', 'Type', 'Stage',
          'Quoted ₹/sq ft', 'Negotiated ₹/sq ft', 'Sold / month', 'Plots', 'Left',
          'Last checked',
        ],
        rows: [
          for (final p in projects)
            [
              p.code, p.name, p.builder, p.village, p.type.label, p.stage.label,
              _n(p.quotedPrice), _n(p.negotiatedPrice),
              plotsPerMonth(p, at)?.toStringAsFixed(1) ?? '',
              _n(p.totalPlots), _n(p.totalAvailable),
              p.lastCheckedAt == null ? '' : _d.format(p.lastCheckedAt!),
            ],
        ],
        rowKeys: [for (final p in projects) p.id],
      ),
    ],
  );
}

// ── Lead comparison ───────────────────────────────────────────────────────

ReportPreviewData leadComparisonReport(
  LandLead lead,
  List<CompetitorProject> all, {
  double radiusKm = 5,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final nearby = nearbyCompetitors(lead, all, radiusKm: radiusKm);
  final s = priceSummary(nearby.map((n) => n.project), now: at);
  final sqft = parseLandExtentSqft(lead.landExtent);
  final acres = sqft == null || sqft <= 0 ? null : sqft / 43560;
  final plots = s == null || acres == null ? null : s.plotsFor(acres);
  final months = plots == null || plots <= 0 ? null : s!.monthsToSell(plots);
  return ReportPreviewData(
    generatedAt: at,
    summary: [
      (label: 'Projects', value: '${nearby.length}'),
      if (s != null) ...[
        (label: 'Suggested ₹/sq ft', value: '${count(s.low)}–${count(s.high)}'),
        (label: 'Median ₹/sq ft', value: count(s.median)),
        (label: 'Average ₹/sq ft', value: count(s.average)),
        if (s.plotsPerMonth != null)
          (label: 'Sold / month (median)', value: s.plotsPerMonth!.toStringAsFixed(1)),
        if (plots != null && plots > 0)
          (label: 'Plots on this land (est.)', value: '$plots'),
        if (months != null)
          (label: 'Sell-out (est.)',
              value: months < 1.5 ? '1 month' : '${months.round()} months'),
      ],
    ],
    sections: [
      ReportPreviewSection(
        title: '#${lead.leadId} ${lead.displayName} · within ${radiusKm.round()} km, '
            'same village or linked',
        headers: comparisonHeaders,
        rows: [for (var i = 0; i < nearby.length; i++) comparisonRow(i, nearby[i])],
        rowKeys: [for (final n in nearby) n.project.id],
        emptyMessage: 'No competitor projects near this lead yet.',
      ),
    ],
  );
}

// ── Price change ──────────────────────────────────────────────────────────

double? _checkPrice(CompetitorCheck c) => c.negotiatedPrice ?? c.quotedPrice;

ReportPreviewData priceChangeReport(
  List<CompetitorProject> all,
  Map<String, List<CompetitorCheck>> checksByProject,
  DateTimeRange range, {
  DateTime? now,
}) {
  final start = DateTime(range.start.year, range.start.month, range.start.day);
  final end = DateTime(range.end.year, range.end.month, range.end.day)
      .add(const Duration(days: 1));
  final changed = <(CompetitorProject, double, double, CompetitorCheck, CompetitorCheck?)>[];
  final same = <(CompetitorProject, CompetitorCheck)>[];
  final notChecked = <CompetitorProject>[];
  for (final p in all) {
    final checks = [...?checksByProject[p.id]]
      ..sort((a, b) => a.checkedAt.compareTo(b.checkedAt));
    final inRange = [
      for (final c in checks)
        if (!c.checkedAt.isBefore(start) && c.checkedAt.isBefore(end)) c,
    ];
    if (inRange.isEmpty) {
      notChecked.add(p);
      continue;
    }
    final latest = inRange.last;
    // Compare with the last check before the period, else the first in it.
    final before = [
      for (final c in checks)
        if (c.checkedAt.isBefore(start) && _checkPrice(c) != null) c,
    ];
    final base = before.isNotEmpty
        ? before.last
        : inRange.firstWhere((c) => _checkPrice(c) != null, orElse: () => inRange.first);
    final nowPrice = _checkPrice(latest);
    final was = _checkPrice(base);
    if (nowPrice != null && was != null && nowPrice != was && !identical(base, latest)) {
      changed.add((p, was, nowPrice, latest, base));
    } else {
      same.add((p, latest));
    }
  }
  changed.sort((a, b) => (b.$3 - b.$2).abs().compareTo((a.$3 - a.$2).abs()));
  notChecked.sort((a, b) => (a.lastCheckedAt ?? DateTime(2000))
      .compareTo(b.lastCheckedAt ?? DateTime(2000)));
  final up = changed.where((c) => c.$3 > c.$2).length;
  return ReportPreviewData(
    generatedAt: now ?? DateTime.now(),
    summary: [
      (label: 'Period', value: '${_d.format(range.start)} – ${_d.format(range.end)}'),
      (label: 'Checked', value: '${changed.length + same.length}'),
      (label: 'Went up', value: '$up'),
      (label: 'Went down', value: '${changed.length - up}'),
      (label: 'Not checked', value: '${notChecked.length}'),
    ],
    sections: [
      ReportPreviewSection(
        title: 'Price changed (negotiated, else quoted ₹/sq ft)',
        headers: const [
          'Code', 'Project', 'Builder', 'Village', 'Was', 'Now', 'Change',
          'Change %', 'Sold then', 'Sold now', 'Checked by', 'On',
        ],
        rows: [
          for (final (p, was, nowPrice, latest, base) in changed)
            [
              p.code, p.name, p.builder, p.village, count(was), count(nowPrice),
              '${nowPrice > was ? '▲' : '▼'} ${count((nowPrice - was).abs())}',
              '${nowPrice > was ? '+' : '−'}${((nowPrice - was).abs() / was * 100).toStringAsFixed(1)}%',
              _n(base?.sold), _n(latest.sold), latest.checkedByName,
              _d.format(latest.checkedAt),
            ],
        ],
        rowKeys: [for (final c in changed) c.$1.id],
        emptyMessage: 'No price changed in this period.',
      ),
      ReportPreviewSection(
        title: 'Checked, price the same',
        headers: const ['Code', 'Project', 'Builder', 'Village', '₹/sq ft', 'Sold', 'Left', 'Checked by', 'On'],
        rows: [
          for (final (p, c) in same)
            [
              p.code, p.name, p.builder, p.village, _n(_checkPrice(c)),
              _n(c.sold), _n(c.available), c.checkedByName, _d.format(c.checkedAt),
            ],
        ],
        rowKeys: [for (final c in same) c.$1.id],
        emptyMessage: 'None.',
      ),
      ReportPreviewSection(
        title: 'Not checked in this period',
        headers: const ['Code', 'Project', 'Builder', 'Village', 'Last checked', 'Owner', 'Re-check due'],
        rows: [
          for (final p in notChecked)
            [
              p.code, p.name, p.builder, p.village,
              p.lastCheckedAt == null ? 'Never' : _d.format(p.lastCheckedAt!),
              p.ownerName,
              p.recheckIsDue(now) ? 'Yes' : 'No',
            ],
        ],
        rowKeys: [for (final p in notChecked) p.id],
        emptyMessage: 'Every project was checked.',
      ),
    ],
  );
}

// ── Builder ───────────────────────────────────────────────────────────────

ReportPreviewData builderReport(List<CompetitorProject> all, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final groups = _groupBy(all, (p) => p.builder);
  final order = groups.keys.toList()
    ..sort((a, b) {
      final n = groups[b]!.length.compareTo(groups[a]!.length);
      return n != 0 ? n : a.compareTo(b);
    });
  final rows = <List<String>>[];
  for (final b in order) {
    final ps = groups[b]!;
    final prices = _sorted([for (final p in ps) if (_priced(p)) p.dealPrice!]);
    final speeds = _sorted([
      for (final p in ps)
        if (plotsPerMonth(p, at) != null) plotsPerMonth(p, at)!,
    ]);
    final plots = ps.fold<int>(0, (a, p) => a + (p.totalPlots ?? 0));
    final sold = ps.fold<int>(0, (a, p) => a + (p.totalSold ?? 0));
    final villages = {for (final p in ps) if (p.village.trim().isNotEmpty) p.village.trim()};
    rows.add([
      b,
      '${ps.length}',
      '${ps.where((p) => p.stage == CompetitorStage.ongoing || p.stage == CompetitorStage.upcoming).length}',
      _n(plots == 0 ? null : plots),
      _n(sold == 0 && plots == 0 ? null : sold),
      plots == 0 ? '' : _pct(sold / plots),
      prices.isEmpty ? '' : count(prices.reduce((a, c) => a + c) / prices.length),
      prices.isEmpty
          ? ''
          : prices.first == prices.last
              ? count(prices.first)
              : '${count(prices.first)}–${count(prices.last)}',
      speeds.isEmpty ? '' : _median(speeds)!.toStringAsFixed(1),
      villages.join(', '),
      [for (final p in ps) p.name].join(', '),
    ]);
  }
  return ReportPreviewData(
    generatedAt: at,
    summary: [
      (label: 'Builders', value: '${groups.length}'),
      (label: 'Projects', value: '${all.length}'),
      (
        label: 'Plots',
        value: count(all.fold<int>(0, (a, p) => a + (p.totalPlots ?? 0)))
      ),
    ],
    sections: [
      ReportPreviewSection(
        title: 'By builder (prices from plotted layouts)',
        headers: const [
          'Builder', 'Projects', 'Selling now', 'Plots', 'Sold', 'Sold %',
          'Average ₹/sq ft', 'Price range', 'Sold / month', 'Villages', 'Projects (names)',
        ],
        rows: rows,
        emptyMessage: 'No competitor projects yet.',
      ),
    ],
  );
}
