import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/land_lead.dart';
import '../../services/app_store.dart';
import '../../services/auth_service.dart';
import '../../services/broker_directory.dart';
import '../../services/report_catalog_service.dart';
import '../../services/role_access.dart';
import '../../theme/app_theme.dart';
import '../../theme/fomra_layout.dart';
import '../../theme/fomra_theme_context.dart';
import '../../widgets/fomra_app_bar.dart';
import '../../widgets/fomra_app_shell.dart';
import '../../widgets/ui/app_components.dart';
import '../../widgets/ui/multi_select_field.dart';
import '../competitors/competitor_reports_ui.dart';
import '../land_lead/filtered_leads_screen.dart';
import 'report_viewer_screen.dart';

/// Management + admins can export reports, and executives can export their own
/// (report data is already scoped to their leads via [AppStore.visibleLeads]).
bool get _reportsCanExport =>
    RoleAccess.canExport || AuthService.instance.isEmployee;

/// The Reports menu: one period, three numbers, six reports.
class ReportsScreen extends StatefulWidget {
  /// Tests: start with these signed dates instead of loading them.
  final Map<String, DateTime>? debugSignedDates;

  const ReportsScreen({super.key, this.debugSignedDates});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  ReportPeriod _period = ReportPeriod.of(ReportPeriodKind.month);
  Map<String, DateTime> _signedDates = const {};

  Set<String> _executive = {};
  Set<String> _district = {};
  Set<String> _village = {};
  Set<String> _broker = {};
  final Set<LeadStatus> _stages = {};

  @override
  void initState() {
    super.initState();
    AppStore.instance.addListener(_rebuild);
    final seeded = widget.debugSignedDates;
    if (seeded != null) {
      _signedDates = seeded;
    } else {
      ReportCatalogService.loadSignedDates().then((d) {
        if (mounted) setState(() => _signedDates = d);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    AppStore.instance.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  bool get _showTeam => AuthService.instance.isManagement || RoleAccess.canApprove;

  /// The reports in [g] this person sees. Team and the management group
  /// are for management and RM / Heads.
  List<ReportKind> _reportsIn(ReportGroup g) => [
        for (final k in ReportKind.values)
          if (k.group == g &&
              (k != ReportKind.team || _showTeam) &&
              (g != ReportGroup.management || _showTeam))
            k,
      ];

  // ── Filters ────────────────────────────────────────────────────────────────

  int get _activeFilterCount =>
      (_executive.isNotEmpty ? 1 : 0) +
      (_district.isNotEmpty ? 1 : 0) +
      (_village.isNotEmpty ? 1 : 0) +
      (_broker.isNotEmpty ? 1 : 0) +
      (_stages.isNotEmpty ? 1 : 0);

  bool get _hasActiveFilters => _activeFilterCount > 0;

  void _clearFilters() {
    setState(() {
      _executive = {};
      _district = {};
      _village = {};
      _broker = {};
      _stages.clear();
    });
  }

  List<String> _distinct(String Function(LandLead l) pick) =>
      AppStore.instance.visibleLeads
          .map(pick)
          .where((v) => v.trim().isNotEmpty)
          .toSet()
          .toList()
        ..sort();

  List<LandLead> get _filteredLeads => AppStore.instance.visibleLeads.where((l) {
        if (_executive.isNotEmpty && !_executive.contains(l.createdByName)) {
          return false;
        }
        if (_district.isNotEmpty && !_district.contains(l.district)) return false;
        if (_village.isNotEmpty && !_village.contains(l.village)) return false;
        if (_broker.isNotEmpty && !_broker.contains(l.brokerDisplayName)) {
          return false;
        }
        if (_stages.isNotEmpty && !_stages.contains(l.status)) return false;
        return true;
      }).toList();

  /// "Filtered: Executive, Village" for the report title line, or null.
  String? get _filterSummary {
    if (!_hasActiveFilters) return null;
    final names = [
      if (_executive.isNotEmpty) 'Executive',
      if (_district.isNotEmpty) 'District',
      if (_village.isNotEmpty) 'Village',
      if (_broker.isNotEmpty) 'Broker',
      if (_stages.isNotEmpty) 'Stage',
    ];
    return 'Filtered: ${names.join(', ')}';
  }

  void _openFilters() {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Filters',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (ctx, a1, a2) {
        final width = math.min(380.0, MediaQuery.sizeOf(ctx).width * 0.88);
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: context.fomraSurface,
            elevation: 12,
            child: SizedBox(
              width: width,
              height: double.infinity,
              child: SafeArea(
                child: StatefulBuilder(
                  builder: (ctx, setSheet) {
                    void apply(VoidCallback fn) {
                      setState(fn);
                      setSheet(() {});
                    }

                    return _filtersDrawer(ctx, apply);
                  },
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, anim, sec, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
            CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    );
  }

  Widget _filtersDrawer(BuildContext context, void Function(VoidCallback) apply) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(children: [
            const Icon(Icons.tune_rounded, size: 20),
            const SizedBox(width: 8),
            Text('Filters',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.fomraTextPrimary)),
            const Spacer(),
            if (_hasActiveFilters)
              TextButton(
                  onPressed: () => apply(_clearFilters),
                  child: const Text('Clear')),
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded),
            ),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              if (_showTeam) ...[
                MultiSelectField<String>(
                  label: 'Executive',
                  icon: Icons.person_outline_rounded,
                  options: _distinct((l) => l.createdByName),
                  selected: _executive,
                  labelOf: (s) => s,
                  onChanged: (v) => apply(() => _executive = v),
                ),
                const SizedBox(height: 8),
              ],
              MultiSelectField<String>(
                label: 'District',
                icon: Icons.map_outlined,
                options: _distinct((l) => l.district),
                selected: _district,
                labelOf: (s) => s,
                onChanged: (v) => apply(() => _district = v),
              ),
              const SizedBox(height: 8),
              MultiSelectField<String>(
                label: 'Village',
                icon: Icons.location_city_outlined,
                options: _distinct((l) => l.village),
                selected: _village,
                labelOf: (s) => s,
                onChanged: (v) => apply(() => _village = v),
              ),
              const SizedBox(height: 8),
              MultiSelectField<String>(
                label: 'Broker',
                icon: Icons.handshake_outlined,
                options: _distinct((l) => l.brokerDisplayName),
                selected: _broker,
                labelOf: (s) => s,
                onChanged: (v) => apply(() => _broker = v),
              ),
              const SizedBox(height: 8),
              MultiSelectField<LeadStatus>(
                label: 'Stage',
                icon: Icons.timeline_rounded,
                options: leadStatusPipelineOrder,
                selected: _stages,
                labelOf: (s) => s.label,
                onChanged: (v) => apply(() => _stages
                  ..clear()
                  ..addAll(v)),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton(
              onPressed: () => Navigator.pop(context),
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46)),
              child: Text(
                  'Apply${_hasActiveFilters ? ' ($_activeFilterCount)' : ''}'),
            ),
          ),
        ),
      ],
    );
  }

  // ── Period ─────────────────────────────────────────────────────────────────

  Future<void> _pickPeriod(ReportPeriodKind kind) async {
    if (kind != ReportPeriodKind.custom) {
      setState(() => _period = ReportPeriod.of(kind));
      return;
    }
    final now = DateTime.now();
    final p = _period;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: p.isAll
          ? null
          : DateTimeRange(
              start: p.start!,
              end: p.end!.subtract(const Duration(days: 1))),
      initialEntryMode: DatePickerEntryMode.input,
    );
    if (picked != null && mounted) {
      setState(() => _period = ReportPeriod.custom(picked.start, picked.end));
    }
  }

  Widget _periodButton() {
    return PopupMenuButton<ReportPeriodKind>(
      tooltip: 'Period',
      onSelected: _pickPeriod,
      itemBuilder: (_) => [
        for (final k in ReportPeriodKind.values)
          CheckedPopupMenuItem(
            value: k,
            checked: _period.kind == k,
            child: Text(k.label),
          ),
      ],
      child: IgnorePointer(
        child: OutlinedButton.icon(
          onPressed: () {},
          icon: const Icon(Icons.calendar_month_outlined, size: 18),
          label: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(_period.label),
            const Icon(Icons.arrow_drop_down_rounded, size: 20),
          ]),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          ),
        ),
      ),
    );
  }

  // ── Opening ────────────────────────────────────────────────────────────────

  void _open(ReportKind kind) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReportViewerScreen(
          kind: kind,
          leads: _filteredLeads,
          period: _period,
          filterSummary: _filterSummary,
          canDownload: _reportsCanExport,
        ),
      ),
    );
  }

  void _openList(String title, List<LandLead> leads) =>
      FilteredLeadsScreen.openList(
        context,
        title: '$title · ${_period.label}',
        subtitle: 'Reports',
        leads: leads,
      );

  static IconData _icon(ReportKind kind) => switch (kind) {
        ReportKind.leadsAdded => Icons.add_location_alt_outlined,
        ReportKind.pipeline => Icons.filter_alt_outlined,
        ReportKind.team => Icons.groups_outlined,
        ReportKind.brokers => Icons.handshake_outlined,
        ReportKind.areas => Icons.map_outlined,
        ReportKind.lostDeals => Icons.trending_down_rounded,
        ReportKind.followUps => Icons.event_repeat_outlined,
        ReportKind.stuck => Icons.hourglass_bottom_rounded,
        ReportKind.activity => Icons.track_changes_outlined,
        ReportKind.weekly => Icons.date_range_outlined,
        ReportKind.landBank => Icons.account_balance_outlined,
        ReportKind.conversion => Icons.moving_rounded,
        ReportKind.discipline => Icons.fact_check_outlined,
      };

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final pad = FomraLayout.pagePadding(context);
    final empty = AppStore.instance.visibleLeads.isEmpty;

    return FomraAppShell(
      currentRoute: '/reports',
      appBar: const FomraAppBar(moduleName: 'Reports'),
      body: ListView(
        padding: pad,
        children: [
          _titleRow(context),
          if (_hasActiveFilters) _filterLine(context),
          const SizedBox(height: 14),
          if (empty)
            const AppCard(
              child: EmptyState(
                icon: Icons.summarize_outlined,
                title: 'No leads yet',
                message: 'Reports fill in once leads are added.',
              ),
            )
          else ...[
            _headline(context),
            const SizedBox(height: 18),
            _reportList(context),
          ],
        ],
      ),
    );
  }

  Widget _titleRow(BuildContext context) {
    final mobile = FomraLayout.isMobile(context);
    final filters = Badge(
      isLabelVisible: _hasActiveFilters,
      label: Text('$_activeFilterCount'),
      child: const Icon(Icons.tune_rounded, size: 18),
    );
    return Row(children: [
      Expanded(
        child: Text(
          'Reports',
          style: TextStyle(
            fontSize: FomraLayout.responsiveClamp(context, min: 20, max: 22),
            fontWeight: FontWeight.w700,
            color: context.fomraTextPrimary,
          ),
        ),
      ),
      _periodButton(),
      const SizedBox(width: 8),
      if (mobile)
        IconButton.outlined(
          tooltip: 'Filters',
          onPressed: _openFilters,
          icon: filters,
        )
      else
        OutlinedButton.icon(
          onPressed: _openFilters,
          icon: filters,
          label: const Text('Filters'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
        ),
    ]);
  }

  Widget _filterLine(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        Icon(Icons.filter_alt_outlined, size: 15, color: context.fomraTextSecondary),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            _filterSummary!,
            style: TextStyle(fontSize: 12.5, color: context.fomraTextSecondary),
          ),
        ),
        TextButton(onPressed: _clearFilters, child: const Text('Clear')),
      ]),
    );
  }

  Widget _headline(BuildContext context) {
    final h = ReportCatalogService.headline(_filteredLeads, _period,
        signedDates: _signedDates);
    final tiles = [
      (label: 'New leads', leads: h.added, icon: Icons.add_location_alt_outlined),
      (label: 'Owner met', leads: h.ownerMet, icon: Icons.groups_outlined),
      (label: 'Signed', leads: h.signed, icon: Icons.verified_outlined),
    ];
    return Row(children: [
      for (var i = 0; i < tiles.length; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            onTap: () => _openList(tiles[i].label, tiles[i].leads),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(tiles[i].icon, size: 18, color: AppColors.primary),
                const SizedBox(height: 8),
                Text(
                  '${tiles[i].leads.length}',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    color: context.fomraTextPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  tiles[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.fomraTextSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ]);
  }

  Widget _reportList(BuildContext context) {
    final mgmt = AuthService.instance.isManagement;
    // Management first for those who manage; executives start with their
    // own follow-up.
    final groups = [
      if (_showTeam) ReportGroup.management,
      ReportGroup.followUp,
      ReportGroup.leads,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final g in groups) ...[
          if (g != groups.first) const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 8),
            child: Text(
              switch (g) {
                ReportGroup.management => 'MANAGEMENT',
                ReportGroup.followUp => 'FOLLOW-UP',
                ReportGroup.leads => 'LEAD REPORTS',
              },
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
                color: context.fomraTextSecondary,
              ),
            ),
          ),
          _groupCard(context, _reportsIn(g),
              competitors: g == ReportGroup.leads && mgmt),
        ],
      ],
    );
  }

  Widget _groupCard(
    BuildContext context,
    List<ReportKind> reports, {
    bool competitors = false,
  }) {
    return AppCard(
      interactive: false,
      padding: const EdgeInsets.symmetric(vertical: 6),
      // ListTile ink needs a Material between it and the card's decoration.
      child: Material(
        type: MaterialType.transparency,
        child: Column(children: [
          for (var i = 0; i < reports.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 64),
            _reportTile(
              context,
              key: ValueKey('report-${reports[i].name}'),
              icon: _icon(reports[i]),
              title: reports[i].label,
              subtitle: reports[i].description,
              scope: reports[i].scopeFor(_period),
              onTap: () => _open(reports[i]),
            ),
          ],
          if (competitors) ...[
            const Divider(height: 1, indent: 64),
            _reportTile(
              context,
              icon: Icons.apartment_outlined,
              title: 'Competitors',
              subtitle: 'Prices near our leads, price changes, builders',
              scope: 'Management',
              onTap: () => showCompetitorReportsMenu(context),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _reportTile(
    BuildContext context, {
    Key? key,
    required IconData icon,
    required String title,
    required String subtitle,
    required String scope,
    required VoidCallback onTap,
  }) {
    return ListTile(
      key: key,
      onTap: onTap,
      contentPadding: const EdgeInsets.fromLTRB(14, 2, 8, 2),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 19, color: AppColors.primary),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: context.fomraTextPrimary,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: context.fomraTextSecondary),
      ),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(scope,
            style: TextStyle(fontSize: 11.5, color: context.fomraTextTertiary)),
        Icon(Icons.chevron_right_rounded, color: context.fomraTextTertiary),
      ]),
    );
  }
}
