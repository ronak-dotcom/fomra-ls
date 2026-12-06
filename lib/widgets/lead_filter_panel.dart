import 'package:flutter/material.dart';

import '../models/land_lead.dart';
import '../models/lead_review.dart';
import '../models/owner_profile.dart';
import '../services/app_store.dart';
import '../services/broker_directory.dart';
import '../services/meeting_flags_index.dart';
import '../theme/app_theme.dart';
import '../theme/fomra_theme_context.dart';
import 'land_workspace_ui.dart' show LandWorkspaceFilters;
import 'ui/multi_select_field.dart';

/// The sections of the filter panel, so a screen that already shows some of
/// them itself (the Project Map's own Stage / Executive / Broker / Date /
/// Review controls) can leave them out instead of showing them twice.
enum FilterSection {
  stage,
  attention,
  property,
  ownerType,
  location,
  source,
  broker,
  brokerChain,
  executive,
  review,
  meetings,
  dates,
}

/// Opens the filter panel (full screen on phones, a side sheet on wider
/// screens); returns the applied filters, or null when closed.
///
/// [leads] is the list the screen filters (search applied). When given, each
/// option shows how many of those leads it has and the button says "Show N
/// leads"; without it (lists that are not plain lead lists) options carry no
/// counts and the button says "Apply filters".
Future<LandWorkspaceFilters?> showLandWorkspaceFilterPanel({
  required BuildContext context,
  required LandWorkspaceFilters initial,
  List<String> employeeNames = const [],
  List<LandLead>? leads,
  bool showLeadSource = true,
  bool showPendingStatus = true,
  bool showReviewStatus = true,
  bool brokerMultiSelect = false,
  Set<FilterSection> hide = const {},
}) {
  // The "Had a management meeting" filter reads meeting history; start
  // loading it while the panel is open.
  MeetingFlagsIndex.instance.ensureLoaded();
  final hidden = {
    ...hide,
    if (!showLeadSource) FilterSection.source,
    if (!showPendingStatus) FilterSection.attention,
    if (!showReviewStatus) FilterSection.review,
    if (employeeNames.isEmpty) FilterSection.executive,
  };
  return showGeneralDialog<LandWorkspaceFilters>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Filters',
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: AppMotion.normal,
    pageBuilder: (ctx, animation, secondaryAnimation) => Align(
      alignment: Alignment.centerRight,
      child: LeadFilterPanel(
        initial: initial,
        employeeNames: employeeNames,
        leads: leads,
        hidden: hidden,
      ),
    ),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(parent: animation, curve: AppMotion.curve);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.08, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// One list of filters, top to bottom, every option a tap-chip (long lists a
/// searchable picker). Filters that repeat another are not offered: Stage
/// already covers "High priority" (New + Negotiation) and the old Meeting /
/// Negotiation / Legal "pending" choices.
class LeadFilterPanel extends StatefulWidget {
  final LandWorkspaceFilters initial;
  final List<String> employeeNames;
  final List<LandLead>? leads;
  final Set<FilterSection> hidden;

  /// Tests: the date the presets count from.
  final DateTime? now;

  const LeadFilterPanel({
    super.key,
    required this.initial,
    this.employeeNames = const [],
    this.leads,
    this.hidden = const {},
    this.now,
  });

  @override
  State<LeadFilterPanel> createState() => _LeadFilterPanelState();
}

/// Quick acre ranges: (label, min, max).
const _acreRanges = <(String, double?, double?)>[
  ('Under 2 ac', null, 2),
  ('2–5 ac', 2, 5),
  ('5–10 ac', 5, 10),
  ('10+ ac', 10, null),
];

/// "Needs attention": the two pending checks Stage does not already cover.
const _attention = <(String, String)>[
  ('survey', 'Survey number missing'),
  ('overdue', 'Open 14+ days'),
];

class _LeadFilterPanelState extends State<LeadFilterPanel> {
  late LandWorkspaceFilters _draft;
  late final TextEditingController _acresMin;
  late final TextEditingController _acresMax;

  DateTime get _now => widget.now ?? DateTime.now();
  bool get _counting => widget.leads != null;
  List<LandLead> get _base => widget.leads ?? AppStore.instance.visibleLeads;
  bool _shows(FilterSection s) => !widget.hidden.contains(s);

  @override
  void initState() {
    super.initState();
    _draft = widget.initial.copy();
    _acresMin = TextEditingController(text: _num(_draft.acresMin));
    _acresMax = TextEditingController(text: _num(_draft.acresMax));
    MeetingFlagsIndex.instance.addListener(_refresh);
  }

  @override
  void dispose() {
    MeetingFlagsIndex.instance.removeListener(_refresh);
    _acresMin.dispose();
    _acresMax.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  static String _num(double? v) => v == null
      ? ''
      : (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString());

  /// The leads every other section lets through — what one section's counts
  /// are taken from, so picking within a section never zeroes its siblings.
  List<LandLead> _without(void Function(LandWorkspaceFilters f) clear) {
    final f = _draft.copy();
    clear(f);
    return [
      for (final l in _base)
        if (f.matches(l)) l,
    ];
  }

  static Map<K, int> _countBy<K>(
      Iterable<LandLead> leads, K Function(LandLead) key) {
    final m = <K, int>{};
    for (final l in leads) {
      final k = key(l);
      m[k] = (m[k] ?? 0) + 1;
    }
    return m;
  }

  /// Distinct non-empty values, sorted, with their counts.
  static Map<String, int> _values(
      Iterable<LandLead> leads, String Function(LandLead) pick) {
    final m = <String, int>{};
    for (final l in leads) {
      final v = pick(l).trim();
      if (v.isNotEmpty) m[v] = (m[v] ?? 0) + 1;
    }
    return Map.fromEntries(m.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final phone = size.width < 600;
    final result = _counting ? _base.where(_draft.matches).length : null;

    final sections = <Widget>[
      if (_shows(FilterSection.stage)) _stage(),
      if (_shows(FilterSection.attention)) _attentionSection(),
      if (_shows(FilterSection.property)) _property(),
      if (_shows(FilterSection.ownerType)) _ownerType(),
      if (_shows(FilterSection.location)) _location(),
      if (_shows(FilterSection.source) ||
          _shows(FilterSection.broker) ||
          _shows(FilterSection.brokerChain))
        _brokerAndSource(),
      if (_shows(FilterSection.executive)) _executive(),
      if (_shows(FilterSection.review) || _shows(FilterSection.meetings))
        _reviewAndMeetings(),
      if (_shows(FilterSection.dates)) _dates(),
    ];

    final panel = Container(
      width: phone ? size.width : 420,
      decoration: BoxDecoration(
        color: context.fomraSurface,
        borderRadius: phone ? null : BorderRadius.circular(AppColors.radiusMd),
        boxShadow: phone ? null : AppColors.elevatedShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Column(children: [
          _header(result),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              itemCount: sections.length,
              separatorBuilder: (_, __) =>
                  Divider(height: 1, color: context.fomraDivider),
              itemBuilder: (_, i) => sections[i],
            ),
          ),
          _footer(result),
        ]),
      ),
    );

    return Material(
      color: Colors.transparent,
      child: SafeArea(
        child: phone
            ? panel
            : Padding(padding: const EdgeInsets.all(12), child: panel),
      ),
    );
  }

  // ── Frame ─────────────────────────────────────────────────────────────────

  Widget _header(int? result) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 8, 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.fomraBorder)),
        ),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Filters',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: context.fomraTextPrimary,
                    )),
                if (result != null)
                  Text(
                    '$result of ${_base.length} leads'
                    '${_draft.hasActive ? ' · ${_draft.activeCount} selected' : ''}',
                    style: TextStyle(
                        fontSize: 12.5, color: context.fomraTextSecondary),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ]),
      );

  Widget _footer(int? result) => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: context.fomraBorder)),
        ),
        child: Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _draft.hasActive
                  ? () => setState(() {
                        _draft.clear();
                        _acresMin.clear();
                        _acresMax.clear();
                      })
                  : null,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Reset',
                  style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: () => Navigator.pop(context, _draft.copy()),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              child: Text(
                result == null
                    ? 'Apply filters'
                    : 'Show $result lead${result == 1 ? '' : 's'}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ]),
      );

  /// A section: title, a "Clear" link while something in it is set, body.
  Widget _section(String title,
      {required bool active,
      required VoidCallback onClear,
      required List<Widget> children}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: context.fomraTextPrimary,
                  )),
            ),
            if (active)
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(onClear),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text('Clear',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      )),
                ),
              ),
          ]),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _subLabel(String text) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 8),
        child: Text(text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.fomraTextSecondary,
            )),
      );

  /// A tap-chip with its lead count. Multi-select sections use [FilterChip],
  /// single-select ones [ChoiceChip].
  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    int? count,
    bool single = false,
    Key? key,
  }) {
    final text = Row(mainAxisSize: MainAxisSize.min, children: [
      // A long option shortens rather than spilling out of the chip.
      Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      if (count != null)
        Text(
          '  $count',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: selected
                ? AppColors.primary.withValues(alpha: 0.8)
                : context.fomraTextTertiary,
          ),
        ),
    ]);
    final labelStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      color: selected ? AppColors.primary : context.fomraTextPrimary,
    );
    final side = BorderSide(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.5)
          : context.fomraBorder,
    );
    final color = AppColors.primary.withValues(alpha: 0.12);
    return single
        ? ChoiceChip(
            key: key,
            label: text,
            selected: selected,
            onSelected: (_) => setState(onTap),
            showCheckmark: false,
            labelStyle: labelStyle,
            selectedColor: color,
            side: side,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          )
        : FilterChip(
            key: key,
            label: text,
            selected: selected,
            onSelected: (_) => setState(onTap),
            showCheckmark: false,
            labelStyle: labelStyle,
            selectedColor: color,
            side: side,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          );
  }

  /// Chips for a fixed set of options. With counts, an option no lead has is
  /// left out (unless it is selected) so the list stays short.
  List<Widget> _chips<T>({
    required List<T> options,
    required String Function(T) labelOf,
    required bool Function(T) isSelected,
    required void Function(T) toggle,
    Map<T, int>? counts,
    bool single = false,
  }) {
    final shown = [
      for (final o in options)
        if (counts == null || (counts[o] ?? 0) > 0 || isSelected(o)) o,
    ];
    // The other filters leave nothing here: say so rather than an empty gap.
    if (shown.isEmpty) {
      return [
        Text('None among these leads',
            style: TextStyle(fontSize: 12.5, color: context.fomraTextTertiary)),
      ];
    }
    return [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in shown)
          _chip(
            label: labelOf(o),
            count: counts == null ? null : counts[o] ?? 0,
            selected: isSelected(o),
            onTap: () => toggle(o),
            single: single,
          ),
      ]),
    ];
  }

  static void _flip<T>(Set<T> set, T v) {
    if (!set.remove(v)) set.add(v);
  }

  /// A searchable picker for long lists, labels carrying counts.
  Widget _picker({
    required String label,
    required IconData icon,
    required Map<String, int> values,
    required Set<String> selected,
    required void Function(Set<String>) onChanged,
  }) =>
      MultiSelectField<String>(
        label: label,
        icon: icon,
        options: values.keys.toList(),
        selected: selected,
        labelOf: (s) =>
            _counting && values[s] != null ? '$s (${values[s]})' : s,
        onChanged: (v) => setState(() => onChanged(v)),
      );

  // ── Sections ──────────────────────────────────────────────────────────────

  Widget _stage() {
    final counts = _counting
        ? _countBy(_without((f) {
            f.statuses.clear();
            f.status = null;
          }), (l) => l.status)
        : null;
    return _section(
      'Stage',
      active: _draft.statuses.isNotEmpty,
      onClear: _draft.statuses.clear,
      children: _chips<LeadStatus>(
        options: LandWorkspaceFilters.statusOptions,
        labelOf: (s) => s.label,
        isSelected: _draft.statuses.contains,
        toggle: (s) => _flip(_draft.statuses, s),
        counts: counts,
      ),
    );
  }

  Widget _attentionSection() {
    Map<String, int>? counts;
    if (_counting) {
      final base = _without((f) => f.pendingStatus = null);
      counts = {
        for (final (v, _) in _attention)
          v: base
              .where(
                  (l) => (LandWorkspaceFilters()..pendingStatus = v).matches(l))
              .length,
      };
    }
    return _section(
      'Needs attention',
      active: _draft.pendingStatus != null,
      onClear: () => _draft.pendingStatus = null,
      children: _chips<String>(
        options: [for (final (v, _) in _attention) v],
        labelOf: (v) => _attention.firstWhere((a) => a.$1 == v).$2,
        isSelected: (v) => _draft.pendingStatus == v,
        toggle: (v) =>
            _draft.pendingStatus = _draft.pendingStatus == v ? null : v,
        counts: counts,
        single: true,
      ),
    );
  }

  Widget _property() {
    final typeCounts = _counting
        ? _countBy(_without((f) => f.landTypes.clear()), (l) => l.landType)
        : null;
    final acreBase = _counting
        ? _without((f) {
            f.acresMin = null;
            f.acresMax = null;
          })
        : const <LandLead>[];
    int inRange(double? lo, double? hi) => acreBase.where((l) {
          final a = LandWorkspaceFilters.leadAcres(l);
          return (lo == null || a >= lo) && (hi == null || a <= hi);
        }).length;
    void setAcres(double? lo, double? hi) {
      _draft.acresMin = lo;
      _draft.acresMax = hi;
      _acresMin.text = _num(lo);
      _acresMax.text = _num(hi);
    }

    InputDecoration box(String label) => InputDecoration(
          labelText: label,
          isDense: true,
          suffixText: 'ac',
          filled: true,
          fillColor: context.fomraSurfaceVar,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
        );

    return _section(
      'Property',
      active: _draft.landTypes.isNotEmpty ||
          _draft.acresMin != null ||
          _draft.acresMax != null,
      onClear: () {
        _draft.landTypes.clear();
        setAcres(null, null);
      },
      children: [
        ..._chips<LandType>(
          options: LandWorkspaceFilters.propertyTypeOptions,
          labelOf: (t) => t.label,
          isSelected: _draft.landTypes.contains,
          toggle: (t) => _flip(_draft.landTypes, t),
          counts: typeCounts,
        ),
        _subLabel('Acres'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (label, lo, hi) in _acreRanges)
            _chip(
              label: label,
              count: _counting ? inRange(lo, hi) : null,
              selected: _draft.acresMin == lo && _draft.acresMax == hi,
              single: true,
              onTap: () => _draft.acresMin == lo && _draft.acresMax == hi
                  ? setAcres(null, null)
                  : setAcres(lo, hi),
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _acresMin,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: box('Min'),
              onChanged: (v) =>
                  setState(() => _draft.acresMin = double.tryParse(v.trim())),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _acresMax,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: box('Max'),
              onChanged: (v) =>
                  setState(() => _draft.acresMax = double.tryParse(v.trim())),
            ),
          ),
        ]),
      ],
    );
  }

  Widget _ownerType() {
    final counts = _counting
        ? _countBy(_without((f) => f.ownerTypes.clear()),
            (l) => l.ownerOccupation.trim())
        : null;
    return _section(
      'Owner type',
      active: _draft.ownerTypes.isNotEmpty,
      onClear: _draft.ownerTypes.clear,
      children: _chips<String>(
        options: [for (final (v, _) in OwnerProfile.types) v],
        labelOf: OwnerProfile.typeShort,
        isSelected: _draft.ownerTypes.contains,
        toggle: (v) => _flip(_draft.ownerTypes, v),
        counts: counts,
      ),
    );
  }

  Widget _location() {
    bool inSet(Set<String> set, String v) =>
        set.isEmpty ||
        set.any((x) => x.trim().toLowerCase() == v.trim().toLowerCase());
    // Each list is taken from the leads the other filters let through, and
    // narrows to the districts (then taluks) picked above it.
    final base = _without((f) {
      f.districts.clear();
      f.taluks.clear();
      f.villages.clear();
      f.district = null;
      f.taluk = null;
      f.village = null;
    });
    final districts = _values(base, (l) => l.district);
    final inDistricts =
        base.where((l) => inSet(_draft.districts, l.district)).toList();
    final taluks = _values(inDistricts, (l) => l.taluk);
    final inTaluks =
        inDistricts.where((l) => inSet(_draft.taluks, l.taluk)).toList();
    final villages = _values(inTaluks, (l) => l.village);

    void prune() {
      final t = _values(base.where((l) => inSet(_draft.districts, l.district)),
          (l) => l.taluk);
      _draft.taluks.retainWhere(t.containsKey);
      final v = _values(
          base.where((l) =>
              inSet(_draft.districts, l.district) &&
              inSet(_draft.taluks, l.taluk)),
          (l) => l.village);
      _draft.villages.retainWhere(v.containsKey);
    }

    return _section(
      'Location',
      active: _draft.districts.isNotEmpty ||
          _draft.taluks.isNotEmpty ||
          _draft.villages.isNotEmpty,
      onClear: () {
        _draft.districts.clear();
        _draft.taluks.clear();
        _draft.villages.clear();
      },
      children: [
        _picker(
          label: 'District',
          icon: Icons.map_outlined,
          values: districts,
          selected: _draft.districts,
          onChanged: (v) {
            _draft.districts
              ..clear()
              ..addAll(v);
            prune();
          },
        ),
        const SizedBox(height: 10),
        _picker(
          label: 'Taluk',
          icon: Icons.account_tree_outlined,
          values: taluks,
          selected: _draft.taluks,
          onChanged: (v) {
            _draft.taluks
              ..clear()
              ..addAll(v);
            prune();
          },
        ),
        const SizedBox(height: 10),
        _picker(
          label: 'Village',
          icon: Icons.location_on_outlined,
          values: villages,
          selected: _draft.villages,
          onChanged: (v) => _draft.villages
            ..clear()
            ..addAll(v),
        ),
      ],
    );
  }

  Widget _brokerAndSource() {
    final sourceCounts = _counting
        ? _countBy(_without((f) => f.sources.clear()), (l) => l.inputSource)
        : null;
    final brokers = _values(_without((f) {
      f.brokers.clear();
      f.broker = null;
    }), (l) => l.brokerDisplayName);
    final chainCounts = _counting
        ? _countBy(
            _without((f) => f.brokerChains.clear())
                .where((l) => l.inputSource == InputSource.broker),
            (l) => l.brokerChain ?? LandWorkspaceFilters.notRecordedChain)
        : null;
    final showSource = _shows(FilterSection.source);
    final showBroker = _shows(FilterSection.broker);
    final showChain = _shows(FilterSection.brokerChain);
    return _section(
      showSource ? 'Source & broker' : 'Broker',
      active: (showSource && _draft.sources.isNotEmpty) ||
          (showBroker && _draft.brokers.isNotEmpty) ||
          (showChain && _draft.brokerChains.isNotEmpty),
      onClear: () {
        if (showSource) _draft.sources.clear();
        if (showBroker) _draft.brokers.clear();
        if (showChain) _draft.brokerChains.clear();
      },
      children: [
        if (showSource)
          ..._chips<InputSource>(
            options: LandWorkspaceFilters.sourceOptions,
            labelOf: (s) => s.label,
            isSelected: _draft.sources.contains,
            toggle: (s) => _flip(_draft.sources, s),
            counts: sourceCounts,
          ),
        if (showBroker) ...[
          if (showSource) const SizedBox(height: 12),
          _picker(
            label: 'Broker',
            icon: Icons.handshake_outlined,
            values: brokers,
            selected: _draft.brokers,
            onChanged: (v) => _draft.brokers
              ..clear()
              ..addAll(v),
          ),
        ],
        if (showChain) ...[
          _subLabel('Does the broker know the owner?'),
          ..._chips<int>(
            options: LandWorkspaceFilters.brokerChainOptions,
            labelOf: LandWorkspaceFilters.brokerChainLabel,
            isSelected: _draft.brokerChains.contains,
            toggle: (c) => _flip(_draft.brokerChains, c),
            counts: chainCounts,
          ),
        ],
      ],
    );
  }

  Widget _executive() {
    final counts = _countBy(_without((f) {
      f.assignedEmployees.clear();
      f.assignedEmployee = null;
    }), (l) => l.createdByName.trim().toLowerCase());
    final values = {
      for (final n in widget.employeeNames)
        n: counts[n.trim().toLowerCase()] ?? 0,
    };
    return _section(
      'Executive',
      active: _draft.assignedEmployees.isNotEmpty,
      onClear: _draft.assignedEmployees.clear,
      children: [
        _picker(
          label: 'Executive',
          icon: Icons.person_outline_rounded,
          values: values,
          selected: _draft.assignedEmployees,
          onChanged: (v) => _draft.assignedEmployees
            ..clear()
            ..addAll(v),
        ),
      ],
    );
  }

  Widget _reviewAndMeetings() {
    final showReview = _shows(FilterSection.review);
    final showMeetings = _shows(FilterSection.meetings);
    Map<ReviewFilter, int>? reviewCounts;
    if (_counting && showReview) {
      final base = _without((f) => f.reviewStatus = null);
      reviewCounts = {
        for (final r in ReviewFilter.values)
          r: base
              .where(
                  (l) => (LandWorkspaceFilters()..reviewStatus = r).matches(l))
              .length,
      };
    }
    int? meetingCount;
    if (_counting && showMeetings) {
      meetingCount = _without((f) => f.hadManagementMeeting = false)
          .where((l) =>
              (LandWorkspaceFilters()..hadManagementMeeting = true).matches(l))
          .length;
    }
    return _section(
      showReview ? 'Property review & meetings' : 'Meetings',
      active: (showReview && _draft.reviewStatus != null) ||
          (showMeetings && _draft.hadManagementMeeting),
      onClear: () {
        if (showReview) _draft.reviewStatus = null;
        if (showMeetings) _draft.hadManagementMeeting = false;
      },
      children: [
        if (showReview)
          ..._chips<ReviewFilter>(
            options: ReviewFilter.values,
            labelOf: (r) => r.chipLabel,
            isSelected: (r) => _draft.reviewStatus == r,
            toggle: (r) =>
                _draft.reviewStatus = _draft.reviewStatus == r ? null : r,
            counts: reviewCounts,
            single: true,
          ),
        if (showMeetings) ...[
          if (showReview) const SizedBox(height: 10),
          Wrap(children: [
            _chip(
              label: 'Had a management meeting',
              count: meetingCount,
              selected: _draft.hadManagementMeeting,
              onTap: () =>
                  _draft.hadManagementMeeting = !_draft.hadManagementMeeting,
            ),
          ]),
        ],
      ],
    );
  }

  /// Quick periods for "Date added": (label, first day).
  List<(String, DateTime)> get _datePresets {
    final t = DateTime(_now.year, _now.month, _now.day);
    return [
      ('This week', t.subtract(Duration(days: t.weekday - 1))),
      ('This month', DateTime(t.year, t.month)),
      ('Last 30 days', t.subtract(const Duration(days: 29))),
      ('Last 3 months', DateTime(t.year, t.month - 3, t.day)),
    ];
  }

  Widget _dates() {
    final base = _counting
        ? _without((f) {
            f.createdFrom = null;
            f.createdTo = null;
          })
        : const <LandLead>[];
    String fmt(DateTime? d) =>
        d == null ? 'Any' : '${d.day}/${d.month}/${d.year}';
    return _section(
      'Date added',
      active: _draft.createdFrom != null || _draft.createdTo != null,
      onClear: () {
        _draft.createdFrom = null;
        _draft.createdTo = null;
      },
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (label, from) in _datePresets)
            _chip(
              label: label,
              count: _counting
                  ? base
                      .where((l) => !l.addedOn.toLocal().isBefore(from))
                      .length
                  : null,
              selected: _draft.createdTo == null && _draft.createdFrom == from,
              single: true,
              onTap: () {
                final on =
                    _draft.createdTo == null && _draft.createdFrom == from;
                _draft.createdFrom = on ? null : from;
                _draft.createdTo = null;
              },
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
              child: _dateButton(
                  'From', fmt(_draft.createdFrom), () => _pickDate(true))),
          const SizedBox(width: 10),
          Expanded(
              child: _dateButton(
                  'To', fmt(_draft.createdTo), () => _pickDate(false))),
        ]),
      ],
    );
  }

  Future<void> _pickDate(bool from) async {
    final initial = (from ? _draft.createdFrom : _draft.createdTo) ?? _now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(_now.year + 1),
      initialEntryMode: DatePickerEntryMode.input,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (from) {
        _draft.createdFrom = DateTime(picked.year, picked.month, picked.day);
      } else {
        _draft.createdTo =
            DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
      }
    });
  }

  Widget _dateButton(String label, String value, VoidCallback onTap) =>
      Material(
        color: context.fomraSurfaceVar,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: context.fomraTextSecondary,
                        )),
                    const SizedBox(height: 2),
                    Text(value,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.fomraTextPrimary,
                        )),
                  ],
                ),
              ),
              Icon(Icons.calendar_today_outlined,
                  size: 14, color: context.fomraTextSecondary),
            ]),
          ),
        ),
      );
}
