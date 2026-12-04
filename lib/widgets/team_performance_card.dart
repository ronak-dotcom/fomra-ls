import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../analytics/monthly_target_progress.dart';
import '../analytics/team_performance.dart';
import '../models/land_lead.dart';
import '../models/land_lead_meeting.dart';
import '../models/monthly_target_submission.dart';
import '../screens/land_lead/filtered_leads_screen.dart';
import '../services/management_bi_activity_service.dart';
import '../services/monthly_target_submission_service.dart';
import '../theme/app_theme.dart';
import '../theme/fomra_theme_context.dart';

/// Home "Team Performance": per executive, overall productivity (the month's
/// targets put together), site visits today / this week / this month and
/// self / management meetings (and broker targets when set), each against
/// the month's approved target, ranked by site visits. Step back a month to
/// see how it ended. Tap an executive for their pipeline (leads,
/// negotiation, legal, closed); tap any number for the properties behind it.
///
/// [leads] is already scoped to what the viewer may see; [onlyExecutive]
/// shows just that person (executives see their own row).
class TeamPerformanceCard extends StatefulWidget {
  final List<LandLead> leads;
  final String? onlyExecutive;

  /// More target lines under a single person's row (e.g. broker targets),
  /// as (label, line).
  final List<(String, TargetLine)> extraLines;

  /// Shown under the rows, e.g. "No target set for November".
  final Widget? note;

  /// Tests: data and clock. When [meetings] / [targets] are given nothing is
  /// loaded.
  final List<LandLeadMeeting>? meetings;
  final List<MonthlyTargetSubmission>? targets;
  final DateTime? now;

  const TeamPerformanceCard({
    super.key,
    required this.leads,
    this.onlyExecutive,
    this.extraLines = const [],
    this.note,
    this.meetings,
    this.targets,
    this.now,
  });

  @override
  State<TeamPerformanceCard> createState() => _TeamPerformanceCardState();
}

class _TeamPerformanceCardState extends State<TeamPerformanceCard> {
  List<LandLeadMeeting> _meetings = const [];
  final _targetsBy = <String, List<MonthlyTargetSubmission>>{};
  final _open = <String>{};

  /// First day of the month shown.
  late DateTime _month;

  /// How far back the month switch goes.
  static const _monthsBack = 12;

  DateTime get _now => widget.now ?? DateTime.now();

  bool get _isCurrent => _month.year == _now.year && _month.month == _now.month;

  /// What the numbers are counted up to: now for this month, the month's
  /// last moment for a past one (its final count).
  DateTime get _asOf => _isCurrent
      ? _now
      : DateTime(_month.year, _month.month + 1)
          .subtract(const Duration(milliseconds: 1));

  String get _period =>
      MonthlyTargetSubmission.periodOf(_month.year, _month.month);

  List<MonthlyTargetSubmission> get _targets =>
      widget.targets ?? _targetsBy[_period] ?? const [];

  bool get _canGoBack =>
      (_now.year * 12 + _now.month) - (_month.year * 12 + _month.month) <
      _monthsBack;

  /// "this month" / "in November".
  String get _monthWord =>
      _isCurrent ? 'this month' : 'in ${DateFormat('MMMM').format(_month)}';

  @override
  void initState() {
    super.initState();
    _month = DateTime(_now.year, _now.month);
    _meetings = widget.meetings ?? const [];
    if (widget.meetings == null) _loadMeetings();
    _loadTargets();
  }

  Future<void> _loadMeetings() async {
    final meetings = await ManagementBiActivityService.loadMeetings();
    if (!mounted) return;
    setState(() => _meetings = meetings);
  }

  /// The approved targets of the month shown (each month loaded once).
  Future<void> _loadTargets() async {
    if (widget.targets != null) return;
    final period = _period;
    if (_targetsBy.containsKey(period)) return;
    final list = await MonthlyTargetSubmissionService.allForPeriod(period)
        .catchError((_) => <MonthlyTargetSubmission>[]);
    if (!mounted) return;
    setState(() => _targetsBy[period] = list);
  }

  void _shiftMonth(int by) {
    setState(() => _month = DateTime(_month.year, _month.month + by));
    _loadTargets();
  }

  void _openList(String title, String subtitle, List<LandLead> leads) {
    if (leads.isEmpty) return;
    FilteredLeadsScreen.openList(context,
        title: title, subtitle: subtitle, leads: leads);
  }

  List<LandLead> _byIds(List<String> ids) {
    final want = ids.toSet();
    final seen = <String>{};
    return [
      for (final l in widget.leads)
        if (want.contains(l.leadId) && seen.add(l.leadId)) l,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final only = widget.onlyExecutive?.trim().toLowerCase();
    final rows = TeamPerformanceRow.build(
      leads: widget.leads,
      meetings: _meetings,
      targets: _targets,
      now: _asOf,
    ).where((r) => only == null || r.executive.toLowerCase() == only).toList();
    final showRank = rows.length > 1;
    final team =
        TargetProductivity.team([for (final r in rows) r.productivity]);
    // Extra lines and the target note are about this month.
    final note = _isCurrent ? widget.note : null;
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 760;
      if (rows.isEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _monthBar(team, showRank: true, wide: wide),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No site visits or targets $_monthWord'
                '${_isCurrent ? ' yet' : ''}.',
                style: TextStyle(
                    fontSize: 13.5, color: context.fomraTextSecondary),
              ),
            ),
            if (note != null) note,
          ],
        );
      }
      // A broker column only when someone set that target this month.
      final brokerCols = (
        meetings: rows.any((r) => r.brokerMeetings.target > 0),
        brokers: rows.any((r) => r.newBrokers.target > 0),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _monthBar(team, showRank: showRank, wide: wide),
          const SizedBox(height: 6),
          if (wide)
            _header(context, brokerCols)
          else if (showRank)
            _teamLine(rows),
          for (final r in rows)
            wide ? _wideRow(r, showRank, brokerCols) : _phoneRow(r, showRank),
          if (!showRank && _isCurrent && widget.extraLines.isNotEmpty)
            Padding(
              padding:
                  EdgeInsets.fromLTRB(wide ? 40 : 14, 4, wide ? 28 : 14, 0),
              child: Column(children: [
                for (final (label, line) in widget.extraLines)
                  _phoneLine(rows.first, label, line),
              ]),
            ),
          if (note != null) ...[
            const SizedBox(height: 10),
            note,
          ],
          const SizedBox(height: 10),
          Text(
            '${showRank ? 'Ranked by site visits $_monthWord (new Lead IDs). ' : ''}'
            'Productivity is the average of each target set for the month, '
            'each counted up to 100%. '
            'Meetings count the first one per land. Bars: green on pace for '
            "${_isCurrent ? "today's date" : 'the month'}, amber behind, red "
            'far behind. Tap '
            '${showRank ? 'a name' : 'your name'} for the pipeline and site age, any '
            'number for the properties.',
            style: TextStyle(
                fontSize: 12, height: 1.4, color: context.fomraTextSecondary),
          ),
        ],
      );
    });
  }

  /// "‹ December 2026 ›" and how the month is going overall.
  Widget _monthBar(TargetProductivity team,
      {required bool showRank, required bool wide}) {
    final month = DateFormat('MMMM y').format(_month);
    final nav = Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        tooltip: 'Previous month',
        visualDensity: VisualDensity.compact,
        onPressed: _canGoBack ? () => _shiftMonth(-1) : null,
        icon: const Icon(Icons.chevron_left_rounded),
      ),
      Text(month,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: context.fomraTextPrimary,
          )),
      IconButton(
        tooltip: 'Next month',
        visualDensity: VisualDensity.compact,
        onPressed: _isCurrent ? null : () => _shiftMonth(1),
        icon: const Icon(Icons.chevron_right_rounded),
      ),
    ]);
    final gone = _isCurrent
        ? '${team.hasTarget ? team.expectedPercent.round() : (_now.day / DateTime(_now.year, _now.month + 1, 0).day * 100).round()}% of the month gone'
        : 'final';
    final muted = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: context.fomraTextSecondary,
    );
    final Widget summary;
    if (showRank && team.hasTarget) {
      summary = Text.rich(
        TextSpan(style: muted, children: [
          const TextSpan(text: 'Team productivity '),
          TextSpan(
            text: team.label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: _productivityColor(context, team),
            ),
          ),
          TextSpan(text: ' · $gone'),
        ]),
      );
    } else if (showRank) {
      summary = Text('No approved targets for $month', style: muted);
    } else {
      summary = Text(_isCurrent ? gone : 'Final for $month', style: muted);
    }
    return wide
        ? Row(children: [nav, const Spacer(), summary])
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              nav,
              Padding(padding: const EdgeInsets.only(left: 12), child: summary),
            ],
          );
  }

  // ── Wide (desktop / tablet) ───────────────────────────────────────────────

  TextStyle _h(BuildContext context) => TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: context.fomraTextTertiary,
      );

  Widget _header(
      BuildContext context, ({bool meetings, bool brokers}) brokerCols) {
    Widget hd(String s, int f) => Expanded(
        flex: f,
        child: Text(s, textAlign: TextAlign.center, style: _h(context)));
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(children: [
        const SizedBox(width: 40),
        Expanded(flex: 4, child: Text('EXECUTIVE', style: _h(context))),
        hd('PRODUCTIVITY', 3),
        if (_isCurrent) ...[
          hd('TODAY', 2),
          hd('WEEK', 2),
        ],
        hd(_isCurrent ? 'SITE VISITS · MONTH' : 'SITE VISITS', 4),
        hd('SELF MEETINGS', 4),
        hd('MGMT MEETINGS', 4),
        if (brokerCols.meetings) hd('BROKER MTGS', 4),
        if (brokerCols.brokers) hd('NEW BROKERS', 4),
        const SizedBox(width: 28),
      ]),
    );
  }

  Widget _wideRow(TeamPerformanceRow r, bool showRank,
      ({bool meetings, bool brokers}) brokerCols) {
    final open = _open.contains(r.executive);
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.fomraDivider)),
      ),
      child: Column(children: [
        InkWell(
          onTap: () => _toggle(r.executive),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              SizedBox(width: 40, child: showRank ? _Rank(r.rank) : null),
              Expanded(flex: 4, child: _name(r)),
              Expanded(flex: 3, child: _productivityCell(r.productivity)),
              if (_isCurrent) ...[
                Expanded(
                    flex: 2,
                    child: _count(
                        r.today,
                        AppColors.success,
                        () => _openList('Site visits · ${r.executive}',
                            'Today · new Lead IDs', r.today))),
                Expanded(
                    flex: 2,
                    child: _count(
                        r.week,
                        AppColors.info,
                        () => _openList('Site visits · ${r.executive}',
                            'This week · new Lead IDs', r.week))),
              ],
              Expanded(flex: 4, child: _target(r, 'Site visits', r.siteVisits)),
              Expanded(
                  flex: 4, child: _target(r, 'Self meetings', r.selfMeetings)),
              Expanded(
                  flex: 4,
                  child:
                      _target(r, 'Management meetings', r.managementMeetings)),
              if (brokerCols.meetings)
                Expanded(
                    flex: 4,
                    child: r.brokerMeetings.target > 0
                        ? _target(r, 'Broker meetings', r.brokerMeetings)
                        : _noTarget()),
              if (brokerCols.brokers)
                Expanded(
                    flex: 4,
                    child: r.newBrokers.target > 0
                        ? _target(r, 'New brokers', r.newBrokers)
                        : _noTarget()),
              SizedBox(
                width: 28,
                child: Icon(
                    open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                    color: context.fomraTextTertiary),
              ),
            ]),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 0, 28, 12),
            child: _pipeline(r),
          ),
      ]),
    );
  }

  // ── Phone ─────────────────────────────────────────────────────────────────

  Widget _teamLine(List<TeamPerformanceRow> rows) {
    int sum(int Function(TeamPerformanceRow) f) =>
        rows.fold(0, (s, r) => s + f(r));
    final target = sum((r) => r.siteVisits.target);
    final month = '${sum((r) => r.siteVisits.achieved)}'
        '${target > 0 ? '/$target' : ''}';
    return Text(
      _isCurrent
          ? 'Team · Today ${sum((r) => r.today.length)} · '
              'Week ${sum((r) => r.week.length)} · Month $month'
          : 'Team · Site visits $month',
      style: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: context.fomraTextSecondary,
      ),
    );
  }

  Widget _phoneRow(TeamPerformanceRow r, bool showRank) {
    final open = _open.contains(r.executive);
    final top = showRank && r.rank == 1;
    Widget stat(String label, List<LandLead> leads, Color color, String sub) =>
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => _openList(
              'Site visits · ${r.executive}', '$sub · new Lead IDs', leads),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Column(children: [
              Text('${leads.length}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: leads.isEmpty ? context.fomraTextTertiary : color,
                  )),
              Text(label, style: _h(context).copyWith(fontSize: 10)),
            ]),
          ),
        );
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: context.fomraSurfaceVar,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color:
              top ? AppColors.gold.withValues(alpha: 0.6) : context.fomraBorder,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                if (showRank) ...[_Rank(r.rank), const SizedBox(width: 10)],
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _toggle(r.executive),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        Flexible(child: _name(r, size: 16)),
                        Icon(
                            open
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 20,
                            color: context.fomraTextTertiary),
                      ]),
                    ),
                  ),
                ),
                if (showRank) ...[
                  const SizedBox(width: 6),
                  _productivityPill(r.productivity),
                ],
                if (_isCurrent) ...[
                  stat('TODAY', r.today, AppColors.success, 'Today'),
                  stat('WEEK', r.week, AppColors.info, 'This week'),
                ],
              ]),
              // A team: one compact block per person (three numbers side
              // by side); your own row: a full line each.
              if (showRank)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    _cell(r, 'Site visits', r.siteVisits),
                    const SizedBox(width: 10),
                    _cell(r, 'Self mtgs', r.selfMeetings,
                        listLabel: 'Self meetings'),
                    const SizedBox(width: 10),
                    _cell(r, 'Mgmt mtgs', r.managementMeetings,
                        listLabel: 'Management meetings'),
                  ]),
                ),
              if (showRank && r.brokerTargets.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(children: [
                    for (final (label, line) in r.brokerTargets) ...[
                      _cell(
                          r,
                          label == 'Broker meetings' ? 'Broker mtgs' : label,
                          line,
                          listLabel: label),
                      const SizedBox(width: 10),
                    ],
                    // Keep the three-across widths of the row above.
                    for (var i = r.brokerTargets.length; i < 3; i++) ...[
                      const Expanded(child: SizedBox()),
                      if (i < 2) const SizedBox(width: 10),
                    ],
                  ]),
                ),
              if (!showRank) ...[
                _productivityLine(r.productivity),
                _phoneLine(r, 'Site visits', r.siteVisits),
                _phoneLine(r, 'Self meetings', r.selfMeetings),
                _phoneLine(r, 'Mgmt meetings', r.managementMeetings,
                    listLabel: 'Management meetings'),
                for (final (label, line) in r.brokerTargets)
                  _phoneLine(r, label, line),
              ],
              if (open) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: context.fomraDivider),
                const SizedBox(height: 10),
                _pipeline(r, compact: true),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// One of three side-by-side numbers in a team member's compact block.
  Widget _cell(TeamPerformanceRow r, String label, TargetLine t,
          {String? listLabel}) =>
      Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => _openLine(r, listLabel ?? label, t),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: context.fomraTextSecondary,
                    )),
                const SizedBox(height: 2),
                _fraction(t, align: TextAlign.left),
                const SizedBox(height: 5),
                _Bar(t.progress),
              ],
            ),
          ),
        ),
      );

  Widget _phoneLine(TeamPerformanceRow r, String label, TargetLine t,
      {String? listLabel}) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => _openLine(r, listLabel ?? label, t),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          SizedBox(
            width: 112,
            child: Text(label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.fomraTextSecondary,
                )),
          ),
          Expanded(child: _Bar(t.progress)),
          const SizedBox(width: 10),
          SizedBox(width: 58, child: _fraction(t, align: TextAlign.right)),
        ]),
      ),
    );
  }

  // ── Shared pieces ─────────────────────────────────────────────────────────

  void _toggle(String exec) => setState(() {
        if (!_open.remove(exec)) _open.add(exec);
      });

  void _openLine(TeamPerformanceRow r, String label, TargetLine t) {
    final leads = _byIds(t.leadIds);
    _openList('$label · ${r.executive}', '${leads.length} $_monthWord', leads);
  }

  Widget _name(TeamPerformanceRow r, {double size = 14.5}) => Text(
        r.executive,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w700,
          color: context.fomraTextPrimary,
        ),
      );

  Widget _count(List<LandLead> leads, Color color, VoidCallback onTap) =>
      Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: leads.isEmpty ? null : onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: leads.isEmpty
                  ? Colors.transparent
                  : color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${leads.length}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: leads.isEmpty ? context.fomraTextTertiary : color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      );

  Widget _fraction(TargetLine t, {TextAlign align = TextAlign.center}) {
    final color = _paceColor(context, paceOf(t.progress), t.achieved);
    return Text.rich(
      TextSpan(children: [
        TextSpan(
          text: '${t.achieved}',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        TextSpan(
          text: t.target > 0 ? ' / ${t.target}' : '',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: context.fomraTextTertiary,
          ),
        ),
      ]),
      textAlign: align,
    );
  }

  Widget _target(TeamPerformanceRow r, String label, TargetLine t) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _openLine(r, label, t),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Column(children: [
            _fraction(t),
            const SizedBox(height: 4),
            _Bar(t.progress),
          ]),
        ),
      );

  /// "Site visits 3/25 · Self meetings 2/10 …" for a tooltip.
  String _partsText(TargetProductivity p) => p.hasTarget
      ? [
          for (final (label, t) in p.parts) '$label ${t.achieved}/${t.target}',
        ].join(' · ')
      : 'No approved target $_monthWord';

  /// Wide table: the percentage over a bar.
  Widget _productivityCell(TargetProductivity p) => Tooltip(
        message: _partsText(p),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Column(children: [
            Text(
              p.hasTarget ? p.label : 'No target',
              textAlign: TextAlign.center,
              style: p.hasTarget
                  ? TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _productivityColor(context, p),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    )
                  : TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: context.fomraTextTertiary,
                    ),
            ),
            const SizedBox(height: 4),
            _Bar.productivity(p),
          ]),
        ),
      );

  /// Phone team block: a small badge next to the name.
  Widget _productivityPill(TargetProductivity p) {
    final color = _productivityColor(context, p);
    return Tooltip(
      message: _partsText(p),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: p.hasTarget ? color.withValues(alpha: 0.12) : null,
          borderRadius: BorderRadius.circular(12),
          border: p.hasTarget ? null : Border.all(color: context.fomraBorder),
        ),
        child: Text(
          p.hasTarget ? p.label : 'No target',
          style: TextStyle(
            fontSize: p.hasTarget ? 13.5 : 11,
            fontWeight: FontWeight.w800,
            color: p.hasTarget ? color : context.fomraTextTertiary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  /// Your own row on a phone: the first, bolder line.
  Widget _productivityLine(TargetProductivity p) => Tooltip(
        message: _partsText(p),
        child: Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 5),
          child: Row(children: [
            SizedBox(
              width: 112,
              child: Text('Productivity',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: context.fomraTextPrimary,
                  )),
            ),
            Expanded(child: _Bar.productivity(p, height: 7)),
            const SizedBox(width: 10),
            SizedBox(
              width: 58,
              child: Text(
                p.label,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: p.hasTarget
                      ? _productivityColor(context, p)
                      : context.fomraTextTertiary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ]),
        ),
      );

  /// A broker column for someone without that target.
  Widget _noTarget() => Text('—',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 14, color: context.fomraTextTertiary));

  Widget _pipeline(TeamPerformanceRow r, {bool compact = false}) {
    Widget tile(String label, List<LandLead> leads, Color color,
            {String? extra, String? short, String sub = 'Pipeline'}) =>
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _openList('$label · ${r.executive}', sub, leads),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: leads.isEmpty
                    ? Colors.transparent
                    : color.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.fomraDivider),
              ),
              child: Column(children: [
                Text(
                  '${leads.length}',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: leads.isEmpty ? context.fomraTextTertiary : color,
                  ),
                ),
                const SizedBox(height: 2),
                Text((compact ? short ?? label : label).toUpperCase(),
                    maxLines: 1, style: _h(context).copyWith(fontSize: 10)),
                if (extra != null)
                  Text(extra,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: color,
                      )),
              ]),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 3, bottom: 6),
          child: Text('PIPELINE · ALL TIME',
              style: _h(context).copyWith(color: AppColors.purple)),
        ),
        IntrinsicHeight(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          tile('Leads', r.leads, context.fomraTextPrimary),
          tile('Negotiation', r.negotiation, AppColors.purple, short: 'Neg.'),
          tile('Legal', r.legal, AppColors.warning),
          tile('Closed', r.closed, AppColors.success,
              extra: r.closed.isEmpty
                  ? null
                  : '${r.closedAcres.toStringAsFixed(1)} ac'),
        ])),
        Padding(
          padding: const EdgeInsets.only(left: 3, top: 12, bottom: 6),
          child: Text('OPEN SITES BY AGE',
              style: _h(context).copyWith(color: AppColors.info)),
        ),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < 4; i++)
              tile(
                  const [
                    '0–30 days',
                    '31–60 days',
                    '61–90 days',
                    '90+ days'
                  ][i],
                  r.openByAge[i],
                  _ageColors[i],
                  short: const ['0–30 d', '31–60 d', '61–90 d', '90+ d'][i],
                  sub: 'Open sites by age'),
          ]),
        ),
      ],
    );
  }
}

final _ageColors = [
  AppColors.success,
  AppColors.info,
  AppColors.warning,
  AppColors.error,
];

Color _paceColor(BuildContext context, TargetPace pace, int achieved) =>
    switch (pace) {
      TargetPace.onPace => AppColors.success,
      TargetPace.behind => AppColors.warning,
      TargetPace.farBehind => AppColors.error,
      TargetPace.none =>
        achieved > 0 ? context.fomraTextPrimary : context.fomraTextTertiary,
    };

Color _productivityColor(BuildContext context, TargetProductivity p) =>
    _paceColor(context, p.pace, p.percent > 0 ? 1 : 0);

class _Bar extends StatelessWidget {
  final double value;
  final TargetPace pace;
  final int achieved;
  final double height;

  _Bar(MonthlyTargetProgress p)
      : value = p.hasTarget ? p.completionPercent / 100 : 0,
        pace = paceOf(p),
        achieved = p.achieved,
        height = 5;

  _Bar.productivity(TargetProductivity p, {this.height = 5})
      : value = p.percent / 100,
        pace = p.pace,
        achieved = p.percent > 0 ? 1 : 0;

  @override
  Widget build(BuildContext context) {
    final color = _paceColor(context, pace, achieved);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: value,
        minHeight: height,
        backgroundColor: pace == TargetPace.none
            ? context.fomraDivider
            : color.withValues(alpha: 0.15),
        valueColor: AlwaysStoppedAnimation(color),
      ),
    );
  }
}

class _Rank extends StatelessWidget {
  final int rank;
  const _Rank(this.rank);

  @override
  Widget build(BuildContext context) {
    final gold = rank == 1;
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: gold
            ? AppColors.gold.withValues(alpha: 0.18)
            : context.fomraSurfaceVar,
        border: Border.all(color: gold ? AppColors.gold : context.fomraBorder),
      ),
      child: Text(
        '#$rank',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: gold ? AppColors.gold : context.fomraTextSecondary,
        ),
      ),
    );
  }
}
