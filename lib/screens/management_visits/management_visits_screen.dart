import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/maptiler_tiles.dart';
import '../../models/land_lead.dart';
import '../../models/mgmt_visit_plan.dart';
import '../../services/app_store.dart';
import '../../services/mgmt_visit_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/fomra_layout.dart';
import '../../theme/fomra_theme_context.dart';
import '../../utils/lead_location_parser.dart';
import '../../utils/mgmt_visit_route.dart';
import '../../widgets/fomra_app_bar.dart';
import '../../widgets/fomra_app_shell.dart';
import '../../widgets/map_layer_toggle.dart';
import '../../widgets/ui/app_components.dart';
import '../../widgets/ui/app_feedback.dart';
import '../land_lead/lead_detail_screen.dart';

/// Management site visits: the sites management hasn't seen yet (list or
/// map, by village) and the one shortlist for the next visit day — anyone
/// adds sites, management confirms, and on the day each site is ticked
/// Visited (logs the management visit) or Skipped with a reason.
class ManagementVisitsScreen extends StatefulWidget {
  /// Tests: show what the service already holds instead of reloading.
  final bool refreshOnOpen;

  const ManagementVisitsScreen({super.key, this.refreshOnOpen = true});

  @override
  State<ManagementVisitsScreen> createState() => _ManagementVisitsScreenState();
}

enum _View { list, map }

class _ManagementVisitsScreenState extends State<ManagementVisitsScreen> {
  _View _view = _View.list;
  String _query = '';
  bool _busy = false;
  LandLead? _selected;

  MgmtVisitService get _svc => MgmtVisitService.instance;

  @override
  void initState() {
    super.initState();
    _svc.addListener(_rebuild);
    AppStore.instance.addListener(_rebuild);
    if (widget.refreshOnOpen) _svc.ensureLoaded(force: true);
  }

  @override
  void dispose() {
    _svc.removeListener(_rebuild);
    AppStore.instance.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() job, {String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      if (done != null && mounted) AppFeedback.success(context, done);
    } catch (e) {
      if (mounted) AppFeedback.error(context, 'Could not save: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openLead(String id) {
    final l = AppStore.instance.visibleLeads
        .where((l) => l.leadId == id)
        .firstOrNull;
    if (l == null) {
      AppFeedback.info(context, 'Lead #$id is not in your list.');
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => LeadDetailScreen(lead: l),
    ));
  }

  Future<void> _toggle(LandLead l, bool add) => _run(
        () => add ? _svc.addLeads([l]) : _svc.removeLead(l.leadId),
      );

  Future<DateTime?> _pickDate(DateTime? initial) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return showDatePicker(
      context: context,
      firstDate: today,
      lastDate: today.add(const Duration(days: 120)),
      initialDate: initial != null && !initial.isBefore(today) ? initial : today,
      helpText: 'Management visit date',
    );
  }

  Future<void> _setDate(MgmtVisitPlan p) async {
    final d = await _pickDate(p.visitDate);
    if (d != null) await _run(() => _svc.setDate(d));
  }

  Future<void> _confirm(MgmtVisitPlan p) async {
    var date = p.visitDate;
    if (date == null) {
      date = await _pickDate(null);
      if (date == null) return;
      await _run(() => _svc.setDate(date));
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm the visit?'),
        content: Text(
          '${MgmtVisitService.dateLabel(date)} · ${p.stops.length} '
          'site${p.stops.length == 1 ? '' : 's'}.\n\nEach executive with a '
          'site on it gets a notification to arrange the owner or broker.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm')),
        ],
      ),
    );
    if (ok == true) {
      await _run(_svc.confirm, done: 'Confirmed. The team has been told.');
    }
  }

  Future<void> _askToConfirm() => _run(_svc.askToConfirm,
      done: 'Management has been asked to confirm.');

  Future<void> _visited(MgmtVisitStop s) =>
      _run(() => _svc.markVisited(s), done: '#${s.leadId} visited.');

  Future<void> _skip(MgmtVisitStop s) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _SkipDialog(),
    );
    if (reason == null) return;
    await _run(() => _svc.markSkipped(s, reason),
        done: '#${s.leadId} skipped. It stays on the due list.');
  }

  Future<void> _finish(MgmtVisitPlan p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Finish the visit day?'),
        content: Text(p.left == 0
            ? 'Every site is ticked.'
            : '${p.left} site${p.left == 1 ? ' is' : 's are'} not ticked. '
                'They stay on the due list for the next visit.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Finish')),
        ],
      ),
    );
    if (ok == true) await _run(_svc.finish, done: 'Visit day finished.');
  }

  Future<void> _discard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard this shortlist?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Discard')),
        ],
      ),
    );
    if (ok == true) await _run(_svc.discard);
  }

  Future<void> _openRoute(Uri link) async {
    try {
      await launchUrl(link, mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) AppFeedback.error(context, 'Could not open Maps: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = FomraLayout.pagePadding(context);
    final leads = AppStore.instance.visibleLeads;
    final due = dueForManagementVisit(leads, _svc.visitedLeadIds);
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final l in due)
        if (q.isEmpty ||
            '${l.leadId} ${l.displayName} ${l.village} ${l.createdByName}'
                .toLowerCase()
                .contains(q))
          l,
    ];
    final open = _svc.open;

    Widget body;
    if (!_svc.isLoaded) {
      body = _svc.lastError != null
          ? AppCard(
              child: EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Could not load the visits',
                message: '${_svc.lastError}',
                action: FilledButton(
                  onPressed: () => _svc.ensureLoaded(force: true),
                  child: const Text('Try again'),
                ),
              ),
            )
          : const Center(
              child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(),
            ));
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (open != null)
          _ShortlistCard(
            plan: open,
            busy: _busy,
            onSetDate: () => _setDate(open),
            onConfirm: () => _confirm(open),
            onAskToConfirm: _askToConfirm,
            onRemove: (s) => _run(() => _svc.removeLead(s.leadId)),
            onVisited: _visited,
            onSkip: _skip,
            onFinish: () => _finish(open),
            onDiscard: _discard,
            onOpenRoute: _openRoute,
            onOpenLead: _openLead,
          )
        else
          AppCard(
            interactive: false,
            child: Row(children: [
              const Icon(Icons.playlist_add_check_rounded,
                  color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'No visit planned. Tick sites below to start the shortlist '
                  'for the next management visit; management confirms it.',
                  style: TextStyle(
                      fontSize: 13, color: context.fomraTextSecondary),
                ),
              ),
            ]),
          ),
        if (_svc.lastDone != null) ...[
          const SizedBox(height: 8),
          Text(
            'Last visit day: ${MgmtVisitService.dateLabel(_svc.lastDone!.visitDate ?? _svc.lastDone!.closedAt)} · '
            'visited ${_svc.lastDone!.visited} of ${_svc.lastDone!.stops.length}',
            style: TextStyle(fontSize: 12.5, color: context.fomraTextTertiary),
          ),
        ],
        const SizedBox(height: 18),
        Row(children: [
          Expanded(
            child: Text(
              'Not yet visited by management · ${due.length}',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: context.fomraTextPrimary,
              ),
            ),
          ),
          SegmentedButton<_View>(
            segments: const [
              ButtonSegment(
                  value: _View.list,
                  icon: Icon(Icons.view_list_rounded),
                  label: Text('List')),
              ButtonSegment(
                  value: _View.map,
                  icon: Icon(Icons.map_outlined),
                  label: Text('Map')),
            ],
            selected: {_view},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _view = s.first),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          'Every lead that isn\'t dropped and has no management site visit '
          'yet. Furthest along first (Legal, Negotiation…), On Hold last.',
          style: TextStyle(fontSize: 12.5, color: context.fomraTextSecondary),
        ),
        const SizedBox(height: 10),
        if (_view == _View.list) ...[
          TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search village, lead ID, executive…',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          if (shown.isEmpty)
            AppCard(
              child: EmptyState(
                icon: Icons.verified_outlined,
                title: due.isEmpty ? 'All caught up' : 'Nothing matches',
                message: due.isEmpty
                    ? 'Management has visited every active site.'
                    : 'Try a different search.',
              ),
            )
          else
            _DueList(
              leads: shown,
              plan: open,
              canChange: MgmtVisitService.canChange(open) && !_busy,
              onToggle: _toggle,
              onOpen: (l) => _openLead(l.leadId),
            ),
        ] else
          SizedBox(
            height: FomraLayout.isMobile(context) ? 460 : 560,
            child: _DueMap(
              leads: due,
              plan: open,
              selected: _selected,
              onSelect: (l) => setState(() => _selected = l),
              canChange: MgmtVisitService.canChange(open) && !_busy,
              onToggle: _toggle,
              onOpen: (l) => _openLead(l.leadId),
            ),
          ),
      ]);
    }

    return FomraAppShell(
      currentRoute: '/management-visits',
      appBar: const FomraAppBar(moduleName: 'Management Visits'),
      body: RefreshIndicator(
        onRefresh: () => _svc.ensureLoaded(force: true),
        child: ListView(
          padding: pad.copyWith(bottom: pad.bottom + 40),
          children: [
            Text(
              'Management visits',
              style: TextStyle(
                fontSize: FomraLayout.responsiveClamp(context, min: 20, max: 22),
                fontWeight: FontWeight.w800,
                color: context.fomraTextPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Plan the next visit so no site is missed: shortlist the sites, '
              'management confirms, tick each one on the day.',
              style: TextStyle(fontSize: 13, color: context.fomraTextSecondary),
            ),
            const SizedBox(height: 14),
            body,
          ],
        ),
      ),
    );
  }
}

// ── Shortlist ───────────────────────────────────────────────────────────────

class _ShortlistCard extends StatelessWidget {
  final MgmtVisitPlan plan;
  final bool busy;
  final VoidCallback onSetDate;
  final VoidCallback onConfirm;
  final VoidCallback onAskToConfirm;
  final ValueChanged<MgmtVisitStop> onRemove;
  final ValueChanged<MgmtVisitStop> onVisited;
  final ValueChanged<MgmtVisitStop> onSkip;
  final VoidCallback onFinish;
  final VoidCallback onDiscard;
  final ValueChanged<Uri> onOpenRoute;
  final ValueChanged<String> onOpenLead;

  const _ShortlistCard({
    required this.plan,
    required this.busy,
    required this.onSetDate,
    required this.onConfirm,
    required this.onAskToConfirm,
    required this.onRemove,
    required this.onVisited,
    required this.onSkip,
    required this.onFinish,
    required this.onDiscard,
    required this.onOpenRoute,
    required this.onOpenLead,
  });

  @override
  Widget build(BuildContext context) {
    final mgmt = MgmtVisitService.canConfirm;
    final mine = {for (final l in AppStore.instance.visibleLeads) l.leadId};
    final stops = routeOrder(plan.stops, (s) => s.point);
    final pts = [
      for (final s in stops)
        if (s.point != null) s.point!,
    ];
    final km = routeKm(pts);
    final links = googleMapsRoutes(pts);
    final canChange = MgmtVisitService.canChange(plan) && !busy;
    final statusColor =
        plan.isConfirmed ? AppColors.success : AppColors.warning;

    return AppCard(
      interactive: false,
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.event_available_outlined,
              size: 20, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Next management visit · ${MgmtVisitService.dateLabel(plan.visitDate)}',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: context.fomraTextPrimary,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(plan.status.label,
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: statusColor)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          [
            '${plan.stops.length} site${plan.stops.length == 1 ? '' : 's'}',
            if (pts.length > 1) 'about ${km.round()} km between them (straight line)',
            plan.isConfirmed
                ? 'confirmed by ${plan.confirmedByName.isEmpty ? 'management' : plan.confirmedByName}'
                : 'started by ${plan.proposedByName.isEmpty ? 'the team' : plan.proposedByName}',
          ].join(' · '),
          style: TextStyle(fontSize: 12.5, color: context.fomraTextSecondary),
        ),
        if (plan.isConfirmed && (plan.visited + plan.skipped) > 0) ...[
          const SizedBox(height: 4),
          Text(
            'Visited ${plan.visited} · Skipped ${plan.skipped} · Left ${plan.left}',
            style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.primary),
          ),
        ],
        const SizedBox(height: 10),
        if (stops.isEmpty)
          Text('No sites yet. Tick sites below to add them.',
              style: TextStyle(fontSize: 13, color: context.fomraTextSecondary))
        else
          for (var i = 0; i < stops.length; i++)
            _StopRow(
              number: i + 1,
              stop: stops[i],
              canAct: mgmt || mine.contains(stops[i].leadId),
              canRemove: canChange && (mgmt || mine.contains(stops[i].leadId)),
              confirmed: plan.isConfirmed,
              busy: busy,
              onRemove: () => onRemove(stops[i]),
              onVisited: () => onVisited(stops[i]),
              onSkip: () => onSkip(stops[i]),
              onOpen: () => onOpenLead(stops[i].leadId),
            ),
        if (pts.length < stops.length)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${stops.length - pts.length} site${stops.length - pts.length == 1 ? ' has' : 's have'} no GPS pin and '
              '${stops.length - pts.length == 1 ? 'is' : 'are'} left out of the route.',
              style: TextStyle(fontSize: 12, color: context.fomraTextTertiary),
            ),
          ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < links.length; i++)
            OutlinedButton.icon(
              onPressed: () => onOpenRoute(links[i]),
              icon: const Icon(Icons.directions_outlined, size: 18),
              label: Text(links.length == 1
                  ? 'Route in Google Maps'
                  : 'Route part ${i + 1}'),
            ),
          if (canChange)
            OutlinedButton.icon(
              onPressed: busy ? null : onSetDate,
              icon: const Icon(Icons.calendar_month_outlined, size: 18),
              label: Text(plan.visitDate == null ? 'Set date' : 'Change date'),
            ),
          if (plan.isDraft && mgmt && plan.stops.isNotEmpty)
            FilledButton.icon(
              onPressed: busy ? null : onConfirm,
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: const Text('Confirm'),
            ),
          if (plan.isDraft && !mgmt && plan.stops.isNotEmpty)
            FilledButton.icon(
              onPressed: busy ? null : onAskToConfirm,
              icon: const Icon(Icons.send_outlined, size: 18),
              label: const Text('Ask management to confirm'),
            ),
          if (plan.isConfirmed && mgmt)
            FilledButton.icon(
              onPressed: busy ? null : onFinish,
              icon: const Icon(Icons.flag_outlined, size: 18),
              label: const Text('Finish visit day'),
            ),
          if (plan.isDraft && MgmtVisitService.canDiscard(plan))
            TextButton(
              onPressed: busy ? null : onDiscard,
              child: const Text('Discard'),
            ),
        ]),
      ]),
    );
  }
}

class _StopRow extends StatelessWidget {
  final int number;
  final MgmtVisitStop stop;
  final bool canAct;
  final bool canRemove;
  final bool confirmed;
  final bool busy;
  final VoidCallback onRemove;
  final VoidCallback onVisited;
  final VoidCallback onSkip;
  final VoidCallback onOpen;

  const _StopRow({
    required this.number,
    required this.stop,
    required this.canAct,
    required this.canRemove,
    required this.confirmed,
    required this.busy,
    required this.onRemove,
    required this.onVisited,
    required this.onSkip,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final s = stop;
    final color = s.isVisited
        ? AppColors.success
        : s.isSkipped
            ? context.fomraTextTertiary
            : AppColors.primary;
    final outcome = s.isVisited
        ? 'Visited${s.decidedByName.isEmpty ? '' : ' · ticked by ${s.decidedByName}'}'
        : s.isSkipped
            ? 'Skipped: ${s.skipReason.isEmpty ? 'no reason' : s.skipReason}'
            : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleAvatar(
          radius: 13,
          backgroundColor: color.withValues(alpha: 0.14),
          child: s.isVisited
              ? Icon(Icons.check_rounded, size: 16, color: color)
              : s.isSkipped
                  ? Icon(Icons.close_rounded, size: 16, color: color)
                  : Text('$number',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: color)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: InkWell(
            onTap: onOpen,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                '#${s.leadId} · ${s.leadLabel}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: context.fomraTextPrimary,
                  decoration: s.isSkipped ? TextDecoration.lineThrough : null,
                ),
              ),
              Text(
                [
                  if (s.village.isNotEmpty) s.village,
                  if (s.executiveName.isNotEmpty) s.executiveName,
                  if (outcome != null) outcome,
                ].join(' · '),
                style: TextStyle(
                    fontSize: 12, color: context.fomraTextSecondary),
              ),
            ]),
          ),
        ),
        if (confirmed && s.isOpen && canAct) ...[
          const SizedBox(width: 6),
          FilledButton(
            onPressed: busy ? null : onVisited,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.success,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: const Text('Visited'),
          ),
          const SizedBox(width: 4),
          OutlinedButton(
            onPressed: busy ? null : onSkip,
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: const Text('Skip'),
          ),
        ] else if (!confirmed && canRemove)
          IconButton(
            tooltip: 'Remove from the shortlist',
            visualDensity: VisualDensity.compact,
            onPressed: onRemove,
            icon: Icon(Icons.close_rounded,
                size: 18, color: context.fomraTextTertiary),
          ),
      ]),
    );
  }
}

class _SkipDialog extends StatefulWidget {
  const _SkipDialog();

  @override
  State<_SkipDialog> createState() => _SkipDialogState();
}

class _SkipDialogState extends State<_SkipDialog> {
  static const _reasons = [
    'Owner / broker not available',
    'Ran out of time',
    'Road or access problem',
    'Weather',
    'Other',
  ];
  String? _reason;
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final other = _reason == 'Other';
    final ok = _reason != null && (!other || _other.text.trim().isNotEmpty);
    return AlertDialog(
      title: const Text('Why was it skipped?'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          RadioGroup<String>(
            groupValue: _reason,
            onChanged: (v) => setState(() => _reason = v),
            child: Column(children: [
              for (final r in _reasons)
                RadioListTile<String>(
                  value: r,
                  title: Text(r, style: const TextStyle(fontSize: 14)),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                ),
            ]),
          ),
          if (other)
            TextField(
              controller: _other,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'What happened?'),
            ),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: ok
              ? () => Navigator.pop(
                  context, other ? _other.text.trim() : _reason)
              : null,
          child: const Text('Skip'),
        ),
      ],
    );
  }
}

// ── Due list ────────────────────────────────────────────────────────────────

String _ageLabel(LandLead l) {
  final d = DateTime.now().difference(l.addedOn).inDays;
  return d <= 0 ? 'added today' : 'added $d day${d == 1 ? '' : 's'} ago';
}

class _DueList extends StatelessWidget {
  final List<LandLead> leads;
  final MgmtVisitPlan? plan;
  final bool canChange;
  final Future<void> Function(LandLead, bool) onToggle;
  final ValueChanged<LandLead> onOpen;

  const _DueList({
    required this.leads,
    required this.plan,
    required this.canChange,
    required this.onToggle,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    // By village, biggest first, so one trip can cover a cluster.
    final byVillage = <String, List<LandLead>>{};
    for (final l in leads) {
      final v = l.village.trim().isEmpty ? 'Village not set' : l.village.trim();
      (byVillage[v] ??= []).add(l);
    }
    final groups = byVillage.entries.toList()
      ..sort((a, b) {
        final c = b.value.length.compareTo(a.value.length);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final g in groups) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
          child: Text(
            '${g.key} · ${g.value.length}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: context.fomraTextSecondary,
            ),
          ),
        ),
        AppCard(
          interactive: false,
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Material(
            type: MaterialType.transparency,
            child: Column(children: [
              for (var i = 0; i < g.value.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 56),
                _DueRow(
                  lead: g.value[i],
                  onShortlist: plan?.has(g.value[i].leadId) ?? false,
                  canChange: canChange,
                  onToggle: onToggle,
                  onOpen: onOpen,
                ),
              ],
            ]),
          ),
        ),
      ],
    ]);
  }
}

class _DueRow extends StatelessWidget {
  final LandLead lead;
  final bool onShortlist;
  final bool canChange;
  final Future<void> Function(LandLead, bool) onToggle;
  final ValueChanged<LandLead> onOpen;

  const _DueRow({
    required this.lead,
    required this.onShortlist,
    required this.canChange,
    required this.onToggle,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final l = lead;
    return ListTile(
      key: ValueKey('due-${l.leadId}'),
      onTap: () => onOpen(l),
      contentPadding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
      leading: Checkbox(
        value: onShortlist,
        onChanged: canChange ? (v) => onToggle(l, v ?? false) : null,
      ),
      title: Text(
        '#${l.leadId} · ${l.displayName}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: context.fomraTextPrimary,
        ),
      ),
      subtitle: Text(
        [
          l.status.label,
          if (l.createdByName.trim().isNotEmpty) l.createdByName.trim(),
          if (l.landExtent.trim().isNotEmpty) l.landExtent.trim(),
          _ageLabel(l),
          if (parseLeadGps(l.gpsCoordinates) == null) 'no GPS pin',
        ].join(' · '),
        maxLines: 2,
        style: TextStyle(fontSize: 12, color: context.fomraTextSecondary),
      ),
    );
  }
}

// ── Map ─────────────────────────────────────────────────────────────────────

class _DueMap extends StatefulWidget {
  final List<LandLead> leads;
  final MgmtVisitPlan? plan;
  final LandLead? selected;
  final ValueChanged<LandLead?> onSelect;
  final bool canChange;
  final Future<void> Function(LandLead, bool) onToggle;
  final ValueChanged<LandLead> onOpen;

  const _DueMap({
    required this.leads,
    required this.plan,
    required this.selected,
    required this.onSelect,
    required this.canChange,
    required this.onToggle,
    required this.onOpen,
  });

  @override
  State<_DueMap> createState() => _DueMapState();
}

class _DueMapState extends State<_DueMap> {
  bool _satellite = false;

  @override
  Widget build(BuildContext context) {
    final pins = [
      for (final l in widget.leads)
        if (parseLeadGps(l.gpsCoordinates) != null)
          (l, parseLeadGps(l.gpsCoordinates)!),
    ];
    final planned = {
      for (final s in widget.plan?.stops ?? const <MgmtVisitStop>[]) s.leadId,
    };
    final sel = widget.selected;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Stack(children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: pins.isEmpty
                ? const LatLng(12.92, 80.05)
                : pins.first.$2,
            initialZoom: 10,
            initialCameraFit: pins.length < 2
                ? null
                : CameraFit.coordinates(
                    coordinates: [for (final p in pins) p.$2],
                    padding: const EdgeInsets.all(40),
                  ),
            onTap: (_, __) => widget.onSelect(null),
          ),
          children: [
            MapTilerTiles.tileLayer(
              urlTemplate: MapTilerTiles.urlFor(satelliteLayer: _satellite),
              satelliteLayer: _satellite,
            ),
            MapTilerTiles.googleCredit(satelliteLayer: _satellite),
            MarkerLayer(markers: [
              for (final (l, pin) in pins)
                Marker(
                  point: pin,
                  width: 60,
                  height: 48,
                  alignment: Alignment.topCenter,
                  child: GestureDetector(
                    onTap: () => widget.onSelect(l),
                    child: _Pin(
                      label: '#${l.leadId}',
                      color: planned.contains(l.leadId)
                          ? AppColors.warning
                          : const Color(0xFF0EA5E9),
                      big: sel?.leadId == l.leadId,
                    ),
                  ),
                ),
            ]),
          ],
        ),
        Positioned(
          left: 10,
          top: 10,
          child: MapLayerToggle(
            satellite: _satellite,
            onChanged: (v) => setState(() => _satellite = v),
          ),
        ),
        Positioned(
          right: 10,
          top: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: context.fomraSurface.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _legend(context, const Color(0xFF0EA5E9), 'Not yet visited'),
              _legend(context, AppColors.warning, 'On the shortlist'),
            ]),
          ),
        ),
        if (sel != null)
          Positioned(
            left: 10,
            right: 10,
            bottom: 10,
            child: AppCard(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('#${sel.leadId} · ${sel.displayName}',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: context.fomraTextPrimary)),
                        Text(
                          [
                            if (sel.village.trim().isNotEmpty) sel.village.trim(),
                            sel.status.label,
                            if (sel.createdByName.trim().isNotEmpty)
                              sel.createdByName.trim(),
                          ].join(' · '),
                          style: TextStyle(
                              fontSize: 12,
                              color: context.fomraTextSecondary),
                        ),
                      ]),
                ),
                TextButton(
                    onPressed: () => widget.onOpen(sel),
                    child: const Text('Open')),
                if (widget.canChange)
                  FilledButton(
                    onPressed: () =>
                        widget.onToggle(sel, !planned.contains(sel.leadId)),
                    child: Text(
                        planned.contains(sel.leadId) ? 'Remove' : 'Add'),
                  ),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _legend(BuildContext context, Color c, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.location_on, size: 16, color: c),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(fontSize: 11.5, color: context.fomraTextPrimary)),
        ],
      );
}

class _Pin extends StatelessWidget {
  final String label;
  final Color color;
  final bool big;
  const _Pin({required this.label, required this.color, this.big = false});

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: color, width: 1.5),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label,
            maxLines: 1,
            style: TextStyle(
                color: color, fontSize: 9.5, fontWeight: FontWeight.w800)),
      ),
      Icon(Icons.location_on, color: color, size: big ? 32 : 26),
    ]);
  }
}
