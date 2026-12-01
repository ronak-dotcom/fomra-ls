import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/land_lead.dart';
import '../../services/app_store.dart';
import '../../services/competitor_service.dart';
import '../../services/report_catalog_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/competitor_reports.dart';
import '../reports/report_viewer_screen.dart';
import 'competitor_detail_screen.dart';
import 'competitor_dialogs.dart';

extension CompetitorReportIcon on CompetitorReport {
  IconData get icon => switch (this) {
        CompetitorReport.areaPrice => Icons.holiday_village_outlined,
        CompetitorReport.leadComparison => Icons.compare_arrows_rounded,
        CompetitorReport.priceChange => Icons.trending_up_rounded,
        CompetitorReport.builder => Icons.apartment_outlined,
      };
}

void _openProject(BuildContext context, String id) =>
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CompetitorDetailScreen(projectId: id),
    ));

Future<double?> _pickRadius(BuildContext context) => showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Projects within',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          ),
          for (final km in const [2.0, 5.0, 10.0])
            ListTile(
              leading: const Icon(Icons.radar_rounded),
              title: Text('${km.round()} km'),
              subtitle: const Text('plus same village and linked projects'),
              onTap: () => Navigator.pop(ctx, km),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );

Future<DateTimeRange?> _pickPeriod(BuildContext context) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  DateTimeRange back(int days) =>
      DateTimeRange(start: today.subtract(Duration(days: days)), end: today);
  final presets = <(String, DateTimeRange?)>[
    ('Last 30 days', back(30)),
    ('Last 90 days', back(90)),
    ('Last 6 months', back(182)),
    ('This year', DateTimeRange(start: DateTime(now.year), end: today)),
    ('Pick dates…', null),
  ];
  final choice = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text('Price changes in',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ),
        for (var i = 0; i < presets.length; i++)
          ListTile(
            leading: Icon(presets[i].$2 == null
                ? Icons.edit_calendar_outlined
                : Icons.date_range_outlined),
            title: Text(presets[i].$1),
            subtitle: presets[i].$2 == null
                ? null
                : Text('${DateFormat('d MMM yyyy').format(presets[i].$2!.start)} – '
                    '${DateFormat('d MMM yyyy').format(presets[i].$2!.end)}'),
            onTap: () => Navigator.pop(ctx, i),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (choice == null || !context.mounted) return null;
  final preset = presets[choice].$2;
  if (preset != null) return preset;
  return showDateRangePicker(
    context: context,
    firstDate: DateTime(2020),
    lastDate: today,
    initialDateRange: back(90),
    initialEntryMode: DatePickerEntryMode.input,
  );
}

/// Opens a competitor report in the report viewer, asking first for what it
/// needs (a lead and distance, or a period). [lead] / [radiusKm] skip those
/// questions (e.g. opened from a lead's Competitors tab).
Future<void> openCompetitorReport(
  BuildContext context,
  CompetitorReport report, {
  LandLead? lead,
  double? radiusKm,
}) async {
  final svc = CompetitorService.instance;
  String? filter;
  late final Future<ReportPreviewData> Function() build;
  switch (report) {
    case CompetitorReport.areaPrice:
      build = () async {
        await svc.ensureLoaded(force: true);
        return areaPriceReport(svc.all);
      };
    case CompetitorReport.builder:
      build = () async {
        await svc.ensureLoaded(force: true);
        return builderReport(svc.all);
      };
    case CompetitorReport.leadComparison:
      final l = lead ??
          await pickOneLead(context,
              leads: AppStore.instance.visibleLeads,
              title: 'Lead comparison report: pick a lead');
      if (l == null || !context.mounted) return;
      final km = radiusKm ?? await _pickRadius(context);
      if (km == null || !context.mounted) return;
      filter = 'Lead #${l.leadId} · within ${km.round()} km';
      build = () async {
        await svc.ensureLoaded(force: true);
        return leadComparisonReport(l, svc.all, radiusKm: km);
      };
    case CompetitorReport.priceChange:
      final range = await _pickPeriod(context);
      if (range == null || !context.mounted) return;
      final f = DateFormat('d MMM yyyy');
      filter = '${f.format(range.start)} – ${f.format(range.end)}';
      build = () async {
        await svc.ensureLoaded(force: true);
        return priceChangeReport(svc.all, await svc.allChecks(), range);
      };
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => ReportViewerScreen.custom(
      title: report.label,
      fileStem: report.fileStem,
      loader: build,
      filterSummary: filter,
      onOpenRowKey: _openProject,
    ),
  ));
}

/// The four reports as a bottom-sheet menu (Competitors and Reports screens).
Future<void> showCompetitorReportsMenu(BuildContext context) async {
  final picked = await showModalBottomSheet<CompetitorReport>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text('Competitor reports',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ),
        for (final r in CompetitorReport.values)
          ListTile(
            leading: Icon(r.icon, color: AppColors.primary),
            title: Text(r.label),
            subtitle: Text(r.description),
            onTap: () => Navigator.pop(ctx, r),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (picked != null && context.mounted) {
    await openCompetitorReport(context, picked);
  }
}
