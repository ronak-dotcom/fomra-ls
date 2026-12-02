import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/land_lead.dart';
import '../../services/report_catalog_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/fomra_layout.dart';
import '../../theme/fomra_theme_context.dart';
import '../../widgets/ui/app_components.dart';
import '../../widgets/ui/app_feedback.dart';
import '../../widgets/ui/app_table.dart';
import '../land_lead/filtered_leads_screen.dart';
import '../land_lead/lead_detail_screen.dart';

/// A report opened full-screen: its key numbers and short tables (the main
/// columns only), every row, searchable when long. Nothing downloads until
/// the user taps Download and picks PDF or Excel — the file has every
/// column and table, including the ones the screen leaves out.
class ReportViewerScreen extends StatefulWidget {
  final ReportKind? kind;
  final List<LandLead> leads;

  /// The period picked on the Reports screen (used by reports that follow it).
  final ReportPeriod period;

  /// A report that isn't a [ReportKind] (e.g. the competitor reports): its
  /// title, file name stem and how to build it.
  final String? title;
  final String? fileStem;
  final Future<ReportPreviewData> Function()? loader;

  /// Opens a row's [ReportPreviewSection.rowKeys] entry.
  final void Function(BuildContext context, String key)? onOpenRowKey;

  /// "Filtered: District Kanchipuram · Executive Devaraj" — shown under the
  /// title so the viewer knows the report is narrowed.
  final String? filterSummary;
  final bool canDownload;

  /// Tests: show this data instead of building it.
  final ReportPreviewData? debugData;

  const ReportViewerScreen({
    super.key,
    required ReportKind this.kind,
    required this.leads,
    this.period = ReportPeriod.all,
    this.filterSummary,
    this.canDownload = true,
    this.debugData,
  })  : title = null,
        fileStem = null,
        loader = null,
        onOpenRowKey = null;

  /// A report built by [loader] instead of the lead report catalog.
  const ReportViewerScreen.custom({
    super.key,
    required String this.title,
    required String this.fileStem,
    required Future<ReportPreviewData> Function() this.loader,
    this.onOpenRowKey,
    this.filterSummary,
    this.canDownload = true,
    this.debugData,
  })  : kind = null,
        leads = const [],
        period = ReportPeriod.all;

  String get label => title ?? kind!.titleFor(period);

  @override
  State<ReportViewerScreen> createState() => _ReportViewerScreenState();
}

class _ReportViewerScreenState extends State<ReportViewerScreen> {
  ReportPreviewData? _data;
  Object? _error;
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.debugData != null) {
      _data = widget.debugData;
      return;
    }
    setState(() => _error = null);
    try {
      final data = widget.loader != null
          ? await widget.loader!()
          : await ReportCatalogService.buildLivePreview(
              kind: widget.kind!,
              leads: widget.leads,
              period: widget.period,
              // Viewing shows every row; only a PDF download is capped.
              capForPdf: false,
            );
      if (mounted) setState(() => _data = data);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _download() async {
    final data = _data;
    if (data == null) return;
    final format = await showModalBottomSheet<ReportFormat>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Download ${widget.label}',
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
            ListTile(
              leading: Icon(Icons.picture_as_pdf_outlined,
                  color: AppColors.error),
              title: const Text('PDF'),
              subtitle: const Text('For sharing and printing'),
              onTap: () => Navigator.pop(ctx, ReportFormat.pdf),
            ),
            ListTile(
              leading: Icon(Icons.table_chart_outlined,
                  color: AppColors.success),
              title: const Text('Excel'),
              subtitle: const Text('Every row, for working with the data'),
              onTap: () => Navigator.pop(ctx, ReportFormat.excel),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (format == null || !mounted) return;
    setState(() => _downloading = true);
    try {
      await ReportCatalogService.exportData(
        data: data,
        title: widget.label,
        fileStem: widget.fileStem ?? widget.kind!.fileStem,
        format: format,
      );
      if (mounted) {
        AppFeedback.success(context,
            'Downloaded as ${format == ReportFormat.pdf ? 'PDF' : 'Excel'}.');
      }
    } catch (e) {
      if (mounted) AppFeedback.error(context, 'Download failed: $e');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      backgroundColor: context.fomraPageBg,
      appBar: AppBar(
        title: Text(widget.label),
        actions: [
          if (widget.canDownload && data != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                onPressed: _downloading ? null : _download,
                icon: _downloading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_rounded, size: 18),
                label: const Text('Download'),
              ),
            ),
        ],
      ),
      body: _error != null
          ? Center(
              child: EmptyState(
                icon: Icons.error_outline_rounded,
                title: 'Could not build the report',
                message: '$_error',
                action: FilledButton(
                    onPressed: _load, child: const Text('Try again')),
              ),
            )
          : data == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: FomraLayout.pagePadding(context),
                  children: [
                    Text(
                      'Generated ${DateFormat('dd MMM yyyy, h:mm a').format(data.generatedAt)}'
                      '${widget.filterSummary == null ? '' : ' · ${widget.filterSummary}'}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: context.fomraTextSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // The first three numbers; the download has them all.
                    _KpiRow(summary: data.summary.take(3).toList()),
                    const SizedBox(height: 18),
                    for (final section in data.sections)
                      if (!section.fileOnly) ...[
                        _SectionView(
                            section: section,
                            onOpenRowKey: widget.onOpenRowKey),
                        const SizedBox(height: 18),
                      ],
                    if (widget.canDownload && _moreInFile(data) != null)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.download_rounded,
                              size: 16, color: context.fomraTextTertiary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _moreInFile(data)!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: context.fomraTextTertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
    );
  }
}

/// "The download also has: Mobile, Rating · tables: Active leads", or null
/// when the screen already shows everything.
String? _moreInFile(ReportPreviewData data) {
  final cols = <String>{
    for (final s in data.sections)
      if (!s.fileOnly) ...s.hiddenHeaders,
  };
  final tables = [
    for (final s in data.sections)
      if (s.fileOnly) s.title,
  ];
  final extraNumbers = data.summary.length > 3;
  if (cols.isEmpty && tables.isEmpty && !extraNumbers) return null;
  return 'Download has more: ${[
    if (cols.isNotEmpty) cols.join(', '),
    if (tables.isNotEmpty)
      '${tables.join(' and ')} table${tables.length == 1 ? '' : 's'}',
    if (extraNumbers) 'more totals',
  ].join(' · ')}.';
}

class _KpiRow extends StatelessWidget {
  final List<({String label, String value})> summary;
  const _KpiRow({required this.summary});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < summary.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: _kpi(context, summary[i])),
        ],
      ],
    );
  }

  Widget _kpi(BuildContext context, ({String label, String value}) s) =>
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(
              color: context.fomraSurface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: context.fomraBorder),
              boxShadow: context.fomraCardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Short figures ("≈ ₹747 Cr") stay on one line and shrink
                // to fit a narrow tile; longer text wraps.
                if (s.value.length > 12)
                  Text(
                    s.value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: context.fomraTextPrimary,
                    ),
                  )
                else
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      s.value,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.4,
                        color: context.fomraTextPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                const SizedBox(height: 2),
                Text(
                  s.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.fomraTextSecondary,
                  ),
                ),
              ],
            ),
          );
}

/// One table of the report: search, sort by any column, and every row
/// (shown 50 at a time so very long reports stay quick).
class _SectionView extends StatefulWidget {
  final ReportPreviewSection section;
  final void Function(BuildContext context, String key)? onOpenRowKey;
  const _SectionView({required this.section, this.onOpenRowKey});

  @override
  State<_SectionView> createState() => _SectionViewState();
}

class _SectionViewState extends State<_SectionView> {
  static const _page = 50;

  /// Search and sort appear once a table is longer than this.
  static const _searchFrom = 8;
  String _query = '';
  int? _sortCol;
  bool _asc = true;
  int _shown = _page;

  /// Numbers ("12", "45%", "1,200") sort as numbers; the rest as text.
  static num? _asNum(String v) =>
      num.tryParse(v.replaceAll(RegExp(r'[,%₹\s]'), ''));

  @override
  Widget build(BuildContext context) {
    final sec = widget.section;
    final q = _query.trim().toLowerCase();
    final idx = <int>[
      for (var i = 0; i < sec.rows.length; i++)
        if (q.isEmpty ||
            sec.rows[i].any((c) => c.toLowerCase().contains(q)))
          i,
    ];
    if (_sortCol != null) {
      final c = _sortCol!;
      idx.sort((a, b) {
        final x = c < sec.rows[a].length ? sec.rows[a][c] : '';
        final y = c < sec.rows[b].length ? sec.rows[b][c] : '';
        final nx = _asNum(x), ny = _asNum(y);
        final r = nx != null && ny != null
            ? nx.compareTo(ny)
            : x.toLowerCase().compareTo(y.toLowerCase());
        return _asc ? r : -r;
      });
    }
    final visible = idx.take(_shown).toList();
    final cols = sec.shownColumns;
    String cell(int row, int c) =>
        c < sec.rows[row].length ? sec.rows[row][c] : '';
    VoidCallback? tapFor(int i) {
      if (widget.onOpenRowKey != null &&
          i < sec.rowKeys.length &&
          sec.rowKeys[i].isNotEmpty) {
        return () => widget.onOpenRowKey!(context, sec.rowKeys[i]);
      }
      if (i >= sec.rowLeads.length || sec.rowLeads[i].isEmpty) return null;
      return () {
        final leads = sec.rowLeads[i];
        if (leads.length == 1) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => LeadDetailScreen(lead: leads.first),
            ),
          );
        } else {
          FilteredLeadsScreen.openList(
            context,
            title: cell(i, cols.first),
            subtitle: sec.title,
            leads: leads,
          );
        }
      };
    }

    return AppCard(
      interactive: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                '${sec.title} · ${sec.count}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: context.fomraTextPrimary,
                ),
              ),
            ),
          ]),
          if (sec.rows.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(sec.emptyMessage,
                  style: TextStyle(color: context.fomraTextSecondary)),
            )
          else ...[
            const SizedBox(height: 10),
            if (sec.rows.length > _searchFrom && !sec.fixed) ...[
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    onChanged: (v) => setState(() {
                      _query = v;
                      _shown = _page;
                    }),
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search_rounded, size: 20),
                      hintText: 'Search this table…',
                    ),
                  ),
                ),
                DropdownButton<int?>(
                  value: _sortCol,
                  hint: const Text('Sort by…'),
                  underline: const SizedBox.shrink(),
                  items: [
                    const DropdownMenuItem<int?>(
                        value: null, child: Text('Original order')),
                    for (final i in cols)
                      DropdownMenuItem<int?>(
                          value: i, child: Text(sec.headers[i])),
                  ],
                  onChanged: (v) => setState(() => _sortCol = v),
                ),
                if (_sortCol != null)
                  IconButton(
                    tooltip: _asc ? 'Ascending' : 'Descending',
                    onPressed: () => setState(() => _asc = !_asc),
                    icon: Icon(_asc
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded),
                  ),
                if (q.isNotEmpty)
                  Text(
                    '${idx.length} match${idx.length == 1 ? '' : 'es'}',
                    style: TextStyle(
                        fontSize: 12.5, color: context.fomraTextSecondary),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            ],
            if (FomraLayout.isMobile(context) && cols.length <= 5)
              _CompactRows(
                headers: [for (final c in cols) sec.headers[c]],
                rows: [
                  for (final i in visible) [for (final c in cols) cell(i, c)],
                ],
                onTap: [for (final i in visible) tapFor(i)],
              )
            else
            AppDataTable(
              minWidth: 110.0 * cols.length,
              columns: [for (final c in cols) AppTableColumn(sec.headers[c])],
              rows: [
                for (final i in visible)
                  AppTableRow(
                    cells: [for (final c in cols) Text(cell(i, c))],
                    onTap: tapFor(i),
                  ),
              ],
            ),
            if (idx.length > visible.length)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(
                  child: OutlinedButton(
                    onPressed: () => setState(() => _shown += _page),
                    child: Text(
                        'Show more (${idx.length - visible.length} left)'),
                  ),
                ),
              ),
            if (sec.rowKeys.isNotEmpty && widget.onOpenRowKey != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Tap a row to open the project.',
                  style: TextStyle(
                      fontSize: 12, color: context.fomraTextTertiary),
                ),
              )
            else if (sec.rowLeads.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Tap a row to open its lands.',
                  style: TextStyle(
                      fontSize: 12, color: context.fomraTextTertiary),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Phones: one line per row — the first column as the title, the rest
/// underneath ("Leads 7 · Acres 25.0"), instead of a card per row.
class _CompactRows extends StatelessWidget {
  final List<String> headers;
  final List<List<String>> rows;
  final List<VoidCallback?> onTap;

  const _CompactRows({
    required this.headers,
    required this.rows,
    required this.onTap,
  });

  static bool _isNumber(String v) =>
      num.tryParse(v.replaceAll(RegExp(r'[,%₹\s]'), '')) != null;

  @override
  Widget build(BuildContext context) {
    // "#123 · Owner" when the first column is an id.
    final idFirst = headers.length > 1 && headers.first.contains('ID');
    final from = idFirst ? 2 : 1;
    return Column(children: [
      for (var r = 0; r < rows.length; r++) ...[
        if (r > 0) Divider(height: 1, color: context.fomraBorder),
        InkWell(
          onTap: onTap[r],
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      idFirst
                          ? '#${rows[r][0]} · ${rows[r][1]}'
                          : rows[r].first,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.fomraTextPrimary,
                      ),
                    ),
                    if (rows[r].length > from) ...[
                      const SizedBox(height: 2),
                      Text(
                        [
                          for (var c = from; c < rows[r].length; c++)
                            if (rows[r][c].trim().isNotEmpty &&
                                rows[r][c] != '-')
                              _isNumber(rows[r][c])
                                  ? '${headers[c]} ${rows[r][c]}'
                                  : rows[r][c],
                        ].join(' · '),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.fomraTextSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onTap[r] != null)
                Icon(Icons.chevron_right_rounded,
                    size: 18, color: context.fomraTextTertiary),
            ]),
          ),
        ),
      ],
    ]);
  }
}
