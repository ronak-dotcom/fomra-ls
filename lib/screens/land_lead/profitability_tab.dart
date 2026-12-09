import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../analytics/profitability.dart';
import '../../models/land_lead.dart';
import '../../services/competitor_service.dart';
import '../../services/profitability_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/fomra_theme_context.dart';
import '../../utils/lead_rate.dart';
import '../../widgets/terms_deal_selector.dart';
import '../../widgets/ui/app_components.dart';
import '../../widgets/ui/app_feedback.dart';

/// Management's profitability sheet for a lead, in the site-sheet format.
///
/// Stage 1 works on the terms typed at the site visit; stage 2 is the
/// revision after the land owner confirms. Figures follow the lead's terms
/// and the nearby competitor prices on their own; management can change any
/// of them (or add cost lines) and the sheet recalculates as they type.
class ProfitabilityTab extends StatefulWidget {
  final LandLead lead;
  const ProfitabilityTab({super.key, required this.lead});

  @override
  State<ProfitabilityTab> createState() => _ProfitabilityTabState();
}

class _StageDraft {
  Map<ProfitField, double> overrides;
  List<ExtraCost> extras;
  String note;
  bool dirty = false;
  _StageDraft({
    Map<ProfitField, double>? overrides,
    List<ExtraCost>? extras,
    this.note = '',
  })  : overrides = {...?overrides},
        extras = [...?extras];

  factory _StageDraft.from(ProfitSheetRecord r) =>
      _StageDraft(overrides: r.overrides, extras: r.extras, note: r.note);
}

class _ProfitabilityTabState extends State<ProfitabilityTab> {
  bool _loading = true;
  String? _error;
  bool _saving = false;
  int _stage = 1;
  Map<int, ProfitSheetRecord> _saved = {};
  final Map<int, _StageDraft> _drafts = {};
  int _extraSeq = 0;

  @override
  void initState() {
    super.initState();
    CompetitorService.instance.addListener(_rebuild);
    CompetitorService.instance.ensureLoaded();
    _load();
  }

  @override
  void dispose() {
    CompetitorService.instance.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final saved = await ProfitabilityService.load(widget.lead.leadId);
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _drafts
          ..clear()
          ..[1] = saved[1] == null ? _StageDraft() : _StageDraft.from(saved[1]!);
        if (saved[2] != null) _drafts[2] = _StageDraft.from(saved[2]!);
        // Open on the latest stage.
        _stage = saved[2] != null ? 2 : 1;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  _StageDraft? get _draft => _drafts[_stage];

  ProfitInputs _inputsFor(int stage) {
    final d = _drafts[stage] ?? _StageDraft();
    return Profitability.autoInputs(
      widget.lead,
      competitors: CompetitorService.instance.all,
      overrides: d.overrides,
      extras: d.extras,
    );
  }

  void _set(ProfitField f, double? v) {
    final d = _draft;
    if (d == null) return;
    setState(() {
      if (v == null) {
        d.overrides.remove(f);
      } else {
        d.overrides[f] = v;
      }
      d.dirty = true;
    });
  }

  void _setExtras(List<ExtraCost> extras) {
    final d = _draft;
    if (d == null) return;
    setState(() {
      d.extras = extras;
      d.dirty = true;
    });
  }

  void _startStage2() {
    final s1 = _drafts[1] ?? _StageDraft();
    setState(() {
      _drafts[2] = _StageDraft(
        overrides: s1.overrides,
        extras: s1.extras,
        note: '',
      )..dirty = true;
      _stage = 2;
    });
  }

  Future<void> _save() async {
    final d = _draft;
    if (d == null) return;
    setState(() => _saving = true);
    try {
      final result = Profitability.compute(_inputsFor(_stage));
      final rec = await ProfitabilityService.save(
        leadId: widget.lead.leadId,
        stage: _stage,
        overrides: d.overrides,
        extras: d.extras,
        note: d.note,
        result: result,
      );
      if (!mounted) return;
      setState(() {
        _saved[_stage] = rec;
        d.dirty = false;
      });
      AppFeedback.success(context, 'Stage $_stage saved.');
    } catch (e) {
      if (mounted) AppFeedback.error(context, 'Could not save: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _discard() {
    setState(() {
      final saved = _saved[_stage];
      if (saved != null) {
        _drafts[_stage] = _StageDraft.from(saved);
      } else if (_stage == 1) {
        _drafts[1] = _StageDraft();
      } else {
        _drafts.remove(2);
        _stage = 1;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const AppCard(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (_error != null) {
      return AppCard(
        child: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load the profitability sheet',
          message: _error,
          action: FilledButton(onPressed: _load, child: const Text('Try again')),
        ),
      );
    }

    final term = LeadRate.of(widget.lead).term;
    final narrow = MediaQuery.sizeOf(context).width < 560;
    final stageTabs = SizedBox(
      width: narrow ? double.infinity : null,
      child: SegmentedButton<int>(
        key: const ValueKey('profit-stage'),
        segments: [
          ButtonSegment(
              value: 1,
              label: Text(narrow ? 'Site visit terms' : 'Stage 1 · Site visit terms')),
          ButtonSegment(
              value: 2,
              label: Text(narrow ? 'Owner confirmed' : 'Stage 2 · Owner confirmed')),
        ],
        selected: {_stage},
        showSelectedIcon: false,
        onSelectionChanged: (s) => setState(() => _stage = s.first),
      ),
    );

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(Icons.calculate_outlined, color: AppColors.primary, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Profitability · Layout',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.fomraTextPrimary)),
          ),
          Text('Management only',
              style: TextStyle(fontSize: 11.5, color: context.fomraTextTertiary)),
        ]),
        const SizedBox(height: 10),
        stageTabs,
      ],
    );

    if (_stage == 2 && _drafts[2] == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppCard(child: header),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Has the land owner confirmed the terms?',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: context.fomraTextPrimary)),
                const SizedBox(height: 6),
                Text(
                  'Stage 2 starts as a copy of stage 1. Change what the owner '
                  'agreed to (land cost, advance, share…) and the sheet '
                  'recalculates. Terms the team updates on the lead flow in '
                  'too.',
                  style: TextStyle(
                      fontSize: 13, color: context.fomraTextSecondary, height: 1.4),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  key: const ValueKey('profit-start-stage2'),
                  onPressed: _startStage2,
                  icon: const Icon(Icons.verified_outlined, size: 18),
                  label: const Text('Start stage 2'),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final inputs = _inputsFor(_stage);
    final result = Profitability.compute(inputs);
    final suggestion = Profitability.suggestion(result, term: term);
    final other = _stage == 2 && _drafts[1] != null
        ? Profitability.compute(_inputsFor(1))
        : null;
    final d = _draft!;
    final saved = _saved[_stage];

    final verdict = _VerdictCard(
      result: result,
      suggestion: suggestion,
      stage1: other,
    );

    final saveBar = Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          key: const ValueKey('profit-save'),
          onPressed: _saving || !d.dirty ? null : _save,
          icon: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.save_outlined, size: 18),
          label: Text('Save stage $_stage'),
        ),
        if (d.dirty)
          TextButton(onPressed: _discard, child: const Text('Discard changes')),
        Text(
          d.dirty
              ? 'Not saved yet'
              : saved == null
                  ? 'Automatic — nothing changed by hand'
                  : 'Saved by ${saved.updatedBy}'
                      '${saved.updatedAt == null ? '' : ' · ${DateFormat('d MMM yyyy, h:mm a').format(saved.updatedAt!)}'}',
          style: TextStyle(
              fontSize: 12,
              color: d.dirty ? AppColors.warning : context.fomraTextTertiary,
              fontWeight: d.dirty ? FontWeight.w600 : FontWeight.w400),
        ),
      ],
    );

    final inputCards = <Widget>[
      _Section(
        title: 'Project snapshot',
        children: [
          _row(inputs, ProfitField.acres),
          _row(inputs, ProfitField.landSqft),
          _row(inputs, ProfitField.plottablePct,
              note: 'Saleable area ${_sqft(result.saleableSqft)}'),
          _row(inputs, ProfitField.builderSharePct),
        ],
      ),
      _Section(
        title: 'Selling price (from competitors)',
        children: [
          _row(inputs, ProfitField.minPrice),
          _row(inputs, ProfitField.maxPrice),
        ],
      ),
      _Section(
        title: 'Land & terms${term.isEmpty ? '' : ' · $term'}',
        children: [
          _row(inputs, ProfitField.landRatePerAcre,
              note: 'Total land cost ${_money(result.landCost)}'),
          _row(inputs, ProfitField.freeMoney),
          _row(inputs, ProfitField.refundableAdvance),
          _row(inputs, ProfitField.advanceYears),
        ],
      ),
      _Section(
        title: 'Costs',
        children: [
          _row(inputs, ProfitField.registrationPct),
          _row(inputs, ProfitField.approvalPerAcre),
          _row(inputs, ProfitField.developmentPerAcre),
          _row(inputs, ProfitField.conversionPerAcre),
          _row(inputs, ProfitField.marketingPerSqft),
          _row(inputs, ProfitField.brokeragePct),
          _row(inputs, ProfitField.interestPct),
          _row(inputs, ProfitField.interestYears),
        ],
      ),
      _Section(
        title: 'Extra costs for this site',
        children: [
          _ExtraCostsEditor(
            key: ValueKey('extras-$_stage'),
            extras: d.extras,
            onChanged: _setExtras,
            newId: () => 'x${DateTime.now().microsecondsSinceEpoch}${_extraSeq++}',
          ),
        ],
      ),
      _Section(
        title: 'Notes',
        children: [
          TextFormField(
            key: ValueKey('profit-note-$_stage'),
            initialValue: d.note,
            maxLines: 3,
            minLines: 2,
            decoration: const InputDecoration(
              hintText: 'What the owner agreed, why a cost changed…',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() {
              d.note = v;
              d.dirty = true;
            }),
          ),
        ],
      ),
    ];

    final resultCards = <Widget>[
      _ResultTables(result: result),
    ];

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 980;
      final body = wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _gap(inputCards),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _gap(resultCards),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _gap([...inputCards, ...resultCards]),
            );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 14),
                verdict,
                const SizedBox(height: 12),
                saveBar,
              ],
            ),
          ),
          const SizedBox(height: 12),
          body,
        ],
      );
    });
  }

  List<Widget> _gap(List<Widget> ws) => [
        for (var i = 0; i < ws.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          ws[i],
        ],
      ];

  Widget _row(ProfitInputs inputs, ProfitField f, {String? note}) =>
      _FieldRow(
        key: ValueKey('profit-${f.key}-$_stage'),
        field: f,
        value: inputs[f],
        source: inputs.sources[f] ?? '',
        edited: _draft?.overrides.containsKey(f) ?? false,
        note: note,
        onChanged: (v) => _set(f, v),
        onReset: () => _set(f, null),
      );
}

// ── Formatting ───────────────────────────────────────────────────────────

final _inr = NumberFormat.decimalPattern('en_IN');

String _money(double v) =>
    '${v < 0 ? '−' : ''}₹${_inr.format(v.abs().round())}';

String _sqft(double v) => '${_inr.format(v.round())} sq ft';

String _plain(double v) {
  if (v == v.roundToDouble()) return _inr.format(v.round());
  final s = v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return s;
}

// ── Pieces ───────────────────────────────────────────────────────────────

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: context.fomraTextPrimary)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      );
}

/// One figure: its label, where it came from, and a box to change it.
class _FieldRow extends StatefulWidget {
  final ProfitField field;
  final double value;
  final String source;
  final bool edited;
  final String? note;
  final ValueChanged<double?> onChanged;
  final VoidCallback onReset;

  const _FieldRow({
    super.key,
    required this.field,
    required this.value,
    required this.source,
    required this.edited,
    required this.onChanged,
    required this.onReset,
    this.note,
  });

  @override
  State<_FieldRow> createState() => _FieldRowState();
}

class _FieldRowState extends State<_FieldRow> {
  late final TextEditingController _c =
      TextEditingController(text: _text(widget.value));
  final _focus = FocusNode();

  bool get _isMoney => switch (widget.field.unit) {
        ProfitUnit.rupees ||
        ProfitUnit.rupeesPerAcre ||
        ProfitUnit.rupeesPerSqft =>
          true,
        _ => false,
      };

  String _text(double v) {
    if (_isMoney) return v == 0 ? '' : '₹${_inr.format(v.round())}';
    if (widget.field.unit == ProfitUnit.sqft) {
      return v == 0 ? '' : _inr.format(v.round());
    }
    return v == 0 && widget.field.unit != ProfitUnit.percent ? '' : _plain(v);
  }

  @override
  void didUpdateWidget(covariant _FieldRow old) {
    super.didUpdateWidget(old);
    // Follow automatic changes (terms / competitor prices / reset) unless
    // the box is being typed in.
    if (!_focus.hasFocus && old.value != widget.value) {
      _c.text = _text(widget.value);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed(String t) {
    final cleaned = t.replaceAll(RegExp(r'[^0-9.]'), '');
    if (cleaned.isEmpty) {
      widget.onChanged(0);
      return;
    }
    final v = double.tryParse(cleaned);
    if (v != null) widget.onChanged(v);
  }

  String get _suffix => switch (widget.field.unit) {
        ProfitUnit.acres => 'acres',
        ProfitUnit.sqft => 'sq ft',
        ProfitUnit.percent => '%',
        ProfitUnit.rupeesPerSqft => '/sq ft',
        ProfitUnit.rupeesPerAcre => '/acre',
        ProfitUnit.rupees => '',
        ProfitUnit.years => 'years',
      };

  @override
  Widget build(BuildContext context) {
    final f = widget.field;
    final short = _isMoney && widget.value >= 100000
        ? formatRupees(widget.value)
        : '';
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(f.label,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.fomraTextPrimary)),
        const SizedBox(height: 2),
        Text(
          widget.edited ? 'Changed by hand' : widget.source,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: 11.5,
              color: widget.edited ? AppColors.warning : context.fomraTextTertiary),
        ),
        if (widget.note != null && widget.note!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(widget.note!,
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: context.fomraTextSecondary)),
        ],
      ],
    );
    final box = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        SizedBox(
          width: MediaQuery.sizeOf(context).width < 420 ? 150 : 176,
          child: TextField(
            controller: _c,
            focusNode: _focus,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: _isMoney
                ? const [RupeeAmountFormatter()]
                : [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            onChanged: _typed,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: context.fomraTextPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            decoration: InputDecoration(
              isDense: true,
              suffixText: _suffix.isEmpty ? null : _suffix,
              hintText: '—',
              filled: widget.edited,
              fillColor: AppColors.warning.withValues(alpha: 0.08),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        if (short.isNotEmpty || widget.edited)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (short.isNotEmpty)
                Text('= $short',
                    style: TextStyle(
                        fontSize: 11.5, color: context.fomraTextSecondary)),
              if (widget.edited)
                TextButton(
                  onPressed: () {
                    _focus.unfocus();
                    widget.onReset();
                  },
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle: const TextStyle(fontSize: 11.5),
                  ),
                  child: const Text('Use automatic'),
                ),
            ],
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: label),
          const SizedBox(width: 10),
          box,
        ],
      ),
    );
  }
}

/// Cost lines the standard sheet doesn't have, added for this site.
class _ExtraCostsEditor extends StatelessWidget {
  final List<ExtraCost> extras;
  final ValueChanged<List<ExtraCost>> onChanged;
  final String Function() newId;

  const _ExtraCostsEditor({
    super.key,
    required this.extras,
    required this.onChanged,
    required this.newId,
  });

  void _update(int i, ExtraCost e) {
    final list = [...extras];
    list[i] = e;
    onChanged(list);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (extras.isEmpty)
          Text(
            'Nothing extra. Add a line for anything this site needs '
            '(compound wall, EB line, road widening…).',
            style: TextStyle(fontSize: 12.5, color: context.fomraTextTertiary),
          ),
        for (var i = 0; i < extras.length; i++)
          _ExtraCostRow(
            key: ValueKey(extras[i].id),
            cost: extras[i],
            onChanged: (e) => _update(i, e),
            onRemove: () => onChanged([...extras]..removeAt(i)),
          ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('profit-add-cost'),
            onPressed: () => onChanged([
              ...extras,
              ExtraCost(id: newId(), label: ''),
            ]),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add cost line'),
          ),
        ),
      ],
    );
  }
}

class _ExtraCostRow extends StatelessWidget {
  final ExtraCost cost;
  final ValueChanged<ExtraCost> onChanged;
  final VoidCallback onRemove;

  const _ExtraCostRow({
    super.key,
    required this.cost,
    required this.onChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final perSqft = cost.basis == ExtraCostBasis.perSqft;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.fomraBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: TextFormField(
                initialValue: cost.label,
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'What is it? e.g. Compound wall',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => onChanged(cost.copyWith(label: v)),
              ),
            ),
            IconButton(
              tooltip: 'Remove',
              onPressed: onRemove,
              icon: Icon(Icons.delete_outline_rounded,
                  color: AppColors.error, size: 20),
            ),
          ]),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<ExtraCostBasis>(
                value: cost.basis,
                isDense: true,
                items: [
                  for (final b in ExtraCostBasis.values)
                    DropdownMenuItem(value: b, child: Text(b.label)),
                ],
                onChanged: (b) =>
                    b == null ? null : onChanged(cost.copyWith(basis: b)),
              ),
              SizedBox(
                width: 150,
                child: TextFormField(
                  initialValue: cost.value == 0
                      ? ''
                      : perSqft
                          ? _plain(cost.value)
                          : '₹${_inr.format(cost.value.round())}',
                  textAlign: TextAlign.right,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: perSqft
                      ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
                      : const [RupeeAmountFormatter()],
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Amount',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (t) => onChanged(cost.copyWith(
                      value: double.tryParse(
                              t.replaceAll(RegExp(r'[^0-9.]'), '')) ??
                          0)),
                ),
              ),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Checkbox(
                  value: cost.withInterest,
                  visualDensity: VisualDensity.compact,
                  onChanged: (v) =>
                      onChanged(cost.copyWith(withInterest: v ?? false)),
                ),
                const Text('Paid before sales (add interest)',
                    style: TextStyle(fontSize: 12.5)),
              ]),
            ],
          ),
        ],
      ),
    );
  }
}

/// The verdict for management, with the return at both prices and what
/// would make the terms work.
class _VerdictCard extends StatelessWidget {
  final ProfitResult result;
  final String suggestion;

  /// Stage 2 only: stage 1's result, to show the change.
  final ProfitResult? stage1;

  const _VerdictCard({
    required this.result,
    required this.suggestion,
    this.stage1,
  });

  static Color colorOf(ProfitVerdict v) => switch (v) {
        ProfitVerdict.viable => AppColors.success,
        ProfitVerdict.marginal => AppColors.warning,
        ProfitVerdict.notViable => AppColors.error,
        ProfitVerdict.needsPrice => AppColors.info,
      };

  static IconData iconOf(ProfitVerdict v) => switch (v) {
        ProfitVerdict.viable => Icons.check_circle_rounded,
        ProfitVerdict.marginal => Icons.error_outline_rounded,
        ProfitVerdict.notViable => Icons.cancel_rounded,
        ProfitVerdict.needsPrice => Icons.help_outline_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final v = result.verdict;
    final c = colorOf(v);
    String ret(double? r) => r == null ? '—' : profitPct(r * 100, digits: 0);
    Widget stat(String label, String value, {Color? color}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(fontSize: 11.5, color: context.fomraTextSecondary)),
            Text(value,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: color ?? context.fomraTextPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        );
    final s1 = stage1;
    return Container(
      key: const ValueKey('profit-verdict'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(iconOf(v), color: c, size: 22),
            const SizedBox(width: 8),
            Text(v.label,
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: c)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Viable means a ${profitPct(viableReturn * 100, digits: 0)}+ return at the minimum price',
                style: TextStyle(fontSize: 11.5, color: context.fomraTextTertiary),
              ),
            ),
          ]),
          if (result.hasPrice) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 22,
              runSpacing: 10,
              children: [
                stat('Return · min price', ret(result.returnMin),
                    color: (result.returnMin ?? 0) < 0 ? AppColors.error : null),
                stat('Return · max price', ret(result.returnMax)),
                stat('Profit · min price', formatRupeesSigned(result.profitMin),
                    color: result.profitMin < 0 ? AppColors.error : null),
                stat('Profit · max price', formatRupeesSigned(result.profitMax)),
                stat('Money put in (with interest)',
                    formatRupees(result.investedWithInterest)),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text(suggestion,
              key: const ValueKey('profit-suggestion'),
              style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                  color: context.fomraTextPrimary)),
          if (s1 != null && s1.hasPrice) ...[
            const SizedBox(height: 10),
            Text(
              'Stage 1 (site visit terms): ${s1.verdict.label} · '
              '${ret(s1.returnMin)} at the min price → now ${ret(result.returnMin)}',
              style: TextStyle(fontSize: 12, color: context.fomraTextSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// "₹1.2 Cr" or "−₹45 L".
String formatRupeesSigned(double v) =>
    v < 0 ? '−${formatRupees(-v)}' : formatRupees(v);

/// The sheet's tables: costing details, selling details and the investment
/// calculation, as in the Excel.
class _ResultTables extends StatelessWidget {
  final ProfitResult result;
  const _ResultTables({required this.result});

  @override
  Widget build(BuildContext context) {
    final r = result;
    final i = r.inputs;
    TextStyle num0([FontWeight w = FontWeight.w500, Color? c]) => TextStyle(
        fontSize: 12.5,
        fontWeight: w,
        color: c ?? context.fomraTextPrimary,
        fontFeatures: const [FontFeature.tabularFigures()]);
    Widget line(String label, String value,
            {bool bold = false, Color? color, String? third}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                      color: context.fomraTextPrimary)),
            ),
            if (third != null)
              SizedBox(
                width: 110,
                child: Text(third,
                    textAlign: TextAlign.right,
                    style: num0(FontWeight.w400, context.fomraTextSecondary)),
              ),
            SizedBox(
              width: 130,
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: num0(bold ? FontWeight.w700 : FontWeight.w500, color)),
            ),
          ]),
        );
    Widget divider() => Divider(height: 10, color: context.fomraBorder);
    final share = i[ProfitField.builderSharePct];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(title: 'Costing details', children: [
          for (final c in r.costs) line(c.label, _money(c.amount)),
          divider(),
          line('Total cost', _money(r.totalCost), bold: true),
        ]),
        const SizedBox(height: 12),
        _Section(title: 'Selling details', children: [
          line('Saleable area', _sqft(r.saleableSqft)),
          line('Builder share', profitPct(share, digits: 1)),
          divider(),
          line('Minimum · ${_money(i[ProfitField.minPrice])}/sq ft',
              _money(r.saleMin)),
          line('Approx. profit (minimum)', _money(r.profitMin),
              bold: true,
              color: r.profitMin < 0 ? AppColors.error : AppColors.success,
              third: r.returnMin == null
                  ? null
                  : profitPct(r.returnMin! * 100, digits: 1)),
          divider(),
          line('Maximum · ${_money(i[ProfitField.maxPrice])}/sq ft',
              _money(r.saleMax)),
          line('Approx. profit (maximum)', _money(r.profitMax),
              bold: true,
              color: r.profitMax < 0 ? AppColors.error : AppColors.success,
              third: r.returnMax == null
                  ? null
                  : profitPct(r.returnMax! * 100, digits: 1)),
        ]),
        const SizedBox(height: 12),
        _Section(title: 'Investment calculation', children: [
          Row(children: [
            const Expanded(child: SizedBox()),
            SizedBox(
              width: 110,
              child: Text('Investment',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: 11.5, color: context.fomraTextTertiary)),
            ),
            SizedBox(
              width: 130,
              child: Text('Interest',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: 11.5, color: context.fomraTextTertiary)),
            ),
          ]),
          for (final (label, amount, interest) in r.investment)
            line(label, _money(interest), third: _money(amount)),
          divider(),
          line('Total', _money(r.interest),
              bold: true, third: _money(r.investedAmount)),
          line('Money put in with interest', _money(r.investedWithInterest),
              bold: true),
        ]),
      ],
    );
  }
}
