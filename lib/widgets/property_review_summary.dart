import 'package:flutter/material.dart';

import '../models/land_lead.dart';
import '../models/lead_review.dart';
import '../screens/land_lead/filtered_leads_screen.dart';
import '../services/lead_review_service.dart';
import '../theme/app_theme.dart';
import '../theme/fomra_theme_context.dart';

/// Home dashboard card (RM / Head for their team, an executive for their own
/// leads):
/// how many active properties are overdue for review, due today, due this
/// week, never reviewed, and reviewed this week. Each tile opens the matching
/// list. Signed / Dropped properties are left out — they need no review.
class PropertyReviewSummary extends StatefulWidget {
  final List<LandLead> leads;

  /// Executives: their reviews waiting for approval (one tile), or null to
  /// leave the tile out.
  final List<LeadReview>? waiting;

  const PropertyReviewSummary({super.key, required this.leads, this.waiting});

  /// The tiles, in the order shown.
  static const tiles = <ReviewFilter>[
    ReviewFilter.overdue,
    ReviewFilter.dueToday,
    ReviewFilter.dueThisWeek,
    ReviewFilter.notReviewed,
    ReviewFilter.reviewedThisWeek,
  ];

  @override
  State<PropertyReviewSummary> createState() => _PropertyReviewSummaryState();
}

class _PropertyReviewSummaryState extends State<PropertyReviewSummary> {
  @override
  void initState() {
    super.initState();
    LeadReviewIndex.instance.addListener(_rebuild);
    // Force: the dashboard is where people come back to check, so show
    // reviews saved on other devices rather than a cached snapshot.
    LeadReviewIndex.instance.ensureLoaded(force: true);
  }

  @override
  void dispose() {
    LeadReviewIndex.instance.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  static (String, Color, IconData) _style(ReviewFilter f) => switch (f) {
        ReviewFilter.overdue => (
            'Overdue',
            AppColors.error,
            Icons.warning_amber_rounded
          ),
        ReviewFilter.dueToday => (
            'Due today',
            AppColors.warning,
            Icons.today_outlined
          ),
        ReviewFilter.dueThisWeek => (
            'Due this week',
            AppColors.info,
            Icons.date_range_outlined
          ),
        ReviewFilter.notReviewed => (
            'Not reviewed',
            AppColors.purple,
            Icons.help_outline_rounded
          ),
        ReviewFilter.reviewedThisWeek => (
            'Reviewed this week',
            AppColors.success,
            Icons.task_alt_rounded
          ),
        _ => (f.label, AppColors.primary, Icons.fact_check_outlined),
      };

  @override
  Widget build(BuildContext context) {
    final index = LeadReviewIndex.instance;
    final active =
        widget.leads.where((l) => !l.status.isTerminal).toList();
    final groups = {
      for (final f in PropertyReviewSummary.tiles)
        f: active.where((l) => f.matches(index.latestFor(l.leadId))).toList(),
    };

    return LayoutBuilder(
      builder: (context, c) {
        const gap = 10.0;
        final perRow = c.maxWidth >= 720 ? 5 : (c.maxWidth >= 420 ? 3 : 2);
        final w = (c.maxWidth - gap * (perRow - 1)) / perRow;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            if (widget.waiting != null)
              SizedBox(
                width: w,
                child: _ReviewTile(
                  label: 'Waiting for approval',
                  color: AppColors.warning,
                  icon: Icons.hourglass_top_rounded,
                  value: '${widget.waiting!.length}',
                  onTap: widget.waiting!.isEmpty
                      ? null
                      : () => FilteredLeadsScreen.openList(
                            context,
                            title: 'Reviews · Waiting for approval',
                            subtitle: 'Your reviews your RM / Head / '
                                'Management has not approved yet',
                            leads: [
                              for (final l in widget.leads)
                                if (widget.waiting!
                                    .any((r) => r.leadId == l.leadId))
                                  l,
                            ],
                          ),
                ),
              ),
            for (final f in PropertyReviewSummary.tiles)
              SizedBox(
                width: w,
                child: _ReviewTile(
                  label: _style(f).$1,
                  color: _style(f).$2,
                  icon: _style(f).$3,
                  // Until the first load lands, show a dash rather than a
                  // misleading 0 / "everything not reviewed".
                  value: index.isLoaded ? '${groups[f]!.length}' : '–',
                  onTap: !index.isLoaded
                      ? null
                      : () => FilteredLeadsScreen.openList(
                            context,
                            title: 'Reviews · ${_style(f).$1}',
                            subtitle: 'Active properties — ${f.label.toLowerCase()}',
                            leads: groups[f]!,
                            reviewFilter: f,
                          ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ReviewTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final IconData icon;
  final VoidCallback? onTap;

  const _ReviewTile({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color.withValues(alpha: 0.25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(icon, size: 15, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: context.fomraTextSecondary,
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 6),
              Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One executive's active properties by review status.
class ExecutiveReviewRow {
  final String executive;
  final List<LandLead> overdue;
  final List<LandLead> today;

  /// Next review in the coming 7 days (after today).
  final List<LandLead> next7;
  final List<LandLead> never;

  const ExecutiveReviewRow({
    required this.executive,
    this.overdue = const [],
    this.today = const [],
    this.next7 = const [],
    this.never = const [],
  });

  int get attention => overdue.length + today.length;

  /// Active properties per executive (who added the lead), the ones with
  /// overdue reviews first.
  static List<ExecutiveReviewRow> of(
    Iterable<LandLead> leads,
    LeadReview? Function(String leadId) latestFor, {
    DateTime? now,
  }) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final week = today.add(const Duration(days: 7));
    final rows = <String, ({
      List<LandLead> overdue,
      List<LandLead> today,
      List<LandLead> next7,
      List<LandLead> never,
    })>{};
    for (final l in leads) {
      if (l.status.isTerminal) continue;
      final who = l.createdByName.trim().isEmpty
          ? 'Unassigned'
          : l.createdByName.trim();
      final r = rows[who] ??=
          (overdue: <LandLead>[], today: <LandLead>[], next7: <LandLead>[], never: <LandLead>[]);
      final latest = latestFor(l.leadId);
      final next = latest?.nextReviewDate;
      if (latest == null) {
        r.never.add(l);
      } else if (next == null) {
        continue;
      } else if (next.isBefore(today)) {
        r.overdue.add(l);
      } else if (next == today) {
        r.today.add(l);
      } else if (!next.isAfter(week)) {
        r.next7.add(l);
      }
    }
    final out = [
      for (final e in rows.entries)
        ExecutiveReviewRow(
          executive: e.key,
          overdue: e.value.overdue,
          today: e.value.today,
          next7: e.value.next7,
          never: e.value.never,
        ),
    ]..sort((a, b) {
        final c = b.overdue.length.compareTo(a.overdue.length);
        if (c != 0) return c;
        final d = b.today.length.compareTo(a.today.length);
        if (d != 0) return d;
        return a.executive.toLowerCase().compareTo(b.executive.toLowerCase());
      });
    return out;
  }
}

/// Management / RM / Head: each executive's reviews — overdue, due today,
/// due in the next 7 days, never reviewed. Every number opens that list.
class ReviewsByExecutive extends StatefulWidget {
  final List<LandLead> leads;
  const ReviewsByExecutive({super.key, required this.leads});

  @override
  State<ReviewsByExecutive> createState() => _ReviewsByExecutiveState();
}

class _ReviewsByExecutiveState extends State<ReviewsByExecutive> {
  @override
  void initState() {
    super.initState();
    LeadReviewIndex.instance.addListener(_rebuild);
    LeadReviewIndex.instance.ensureLoaded();
  }

  @override
  void dispose() {
    LeadReviewIndex.instance.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  static const _cols = <(String, String)>[
    ('Overdue', 'review overdue'),
    ('Today', 'review due today'),
    ('Next 7 days', 'review due in the next 7 days'),
    ('Never', 'never reviewed'),
  ];

  @override
  Widget build(BuildContext context) {
    final index = LeadReviewIndex.instance;
    if (!index.isLoaded) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
            child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    final rows = ExecutiveReviewRow.of(widget.leads, index.latestFor);
    if (rows.isEmpty) {
      return Text('No active properties.',
          style: TextStyle(color: context.fomraTextSecondary));
    }
    final colors = [
      AppColors.error,
      AppColors.warning,
      AppColors.info,
      AppColors.purple,
    ];
    List<LandLead> cell(ExecutiveReviewRow r, int i) =>
        [r.overdue, r.today, r.next7, r.never][i];
    final total = ExecutiveReviewRow(
      executive: 'Total',
      overdue: [for (final r in rows) ...r.overdue],
      today: [for (final r in rows) ...r.today],
      next7: [for (final r in rows) ...r.next7],
      never: [for (final r in rows) ...r.never],
    );

    Widget head(String t, {TextAlign align = TextAlign.center}) => Text(
          t,
          textAlign: align,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: context.fomraTextSecondary,
          ),
        );

    Widget num(ExecutiveReviewRow r, int i, {bool bold = false}) {
      final list = cell(r, i);
      final n = list.length;
      return InkWell(
        key: ValueKey('rbe-${r.executive}-$i'),
        borderRadius: BorderRadius.circular(6),
        onTap: n == 0
            ? null
            : () => FilteredLeadsScreen.openList(
                  context,
                  title: '${r.executive} · ${_cols[i].$1}',
                  subtitle: '$n active ${n == 1 ? 'property' : 'properties'} · '
                      '${_cols[i].$2}',
                  leads: list,
                  reviewFilter: _filterFor(i),
                ),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: n == 0
              ? null
              : BoxDecoration(
                  color: colors[i].withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(6),
                ),
          child: Text(
            n == 0 ? '–' : '$n',
            style: TextStyle(
              fontSize: 14,
              fontWeight: bold || n > 0 ? FontWeight.w700 : FontWeight.w400,
              color: n == 0 ? context.fomraTextTertiary : colors[i],
              decoration: n == 0 ? null : TextDecoration.underline,
              decorationColor: colors[i].withValues(alpha: 0.5),
            ),
          ),
        ),
      );
    }

    TableRow rowOf(ExecutiveReviewRow r, {bool bold = false}) => TableRow(
          decoration: bold
              ? BoxDecoration(
                  border: Border(top: BorderSide(color: context.fomraBorder)))
              : null,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                r.executive,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
                  color: context.fomraTextPrimary,
                ),
              ),
            ),
            for (var i = 0; i < _cols.length; i++)
              Padding(
                padding: const EdgeInsets.all(2),
                child: num(r, i, bold: bold),
              ),
          ],
        );

    return Table(
      columnWidths: const {
        0: FlexColumnWidth(),
        1: FixedColumnWidth(56),
        2: FixedColumnWidth(48),
        3: FixedColumnWidth(66),
        4: FixedColumnWidth(48),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: head('Executive', align: TextAlign.left),
          ),
          for (final c in _cols) head(c.$1),
        ]),
        for (final r in rows) rowOf(r),
        if (rows.length > 1) rowOf(total, bold: true),
      ],
    );
  }

  static ReviewFilter? _filterFor(int i) => switch (i) {
        0 => ReviewFilter.overdue,
        1 => ReviewFilter.dueToday,
        2 => ReviewFilter.upcoming,
        _ => ReviewFilter.notReviewed,
      };
}
