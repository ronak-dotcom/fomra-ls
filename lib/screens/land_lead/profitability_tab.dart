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
/// Summary first: the verdict, the key figures and a minimum / maximum
/// summary fit on one screen; the cost lines and the upfront investment fold
/// away; every figure is changed in the "Edit figures" panel, which keeps
/// the live result at its top.
///
/// Stage 1 works on the terms typed at the site visit; stage 2 is the
/// revision after the land owner confirms. Figures follow the lead's terms
/// and the nearby competitor prices on their own until changed by hand.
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
          ..[1] =
              saved[1] == null ? _StageDraft() : _StageDraft.from(saved[1]!);
        if (saved[2] != null) _drafts[2] = _StageDraft.from(saved[2]!);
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

  void _setNote(String note) {
    final d = _draft;
    if (d == null) return;
    setState(() {
      d.note = note;
      d.dirty = true;
    });
  }

  void _startStage2() {
    final s1 = _drafts[1] ?? _StageDraft();
    setState(() {
      _drafts[2] = _StageDraft(overrides: s1.overrides, extras: s1.extras)
        ..dirty = true;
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

  /// All the figures, in a side panel (bottom sheet on phones) with the
  /// live result at its top.
  Future<void> _openEditor() async {
    final term = LeadRate.of(widget.lead).term;
    final panel = _EditorPanel(
      stage: _stage,
      term: term,
      draft: () => _draft!,
      inputs: () => _inputsFor(_stage),
      onSet: _set,
      onExtras: _setExtras,
      onNote: _setNote,
      newExtraId: () =>
          'x${DateTime.now().microsecondsSinceEpoch}${_extraSeq++}',
    );
    final wide = MediaQuery.sizeOf(context).width >= 900;
    if (wide) {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: Colors.black26,
        pageBuilder: (ctx, _, __) => Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: ctx.fomraPageBg,
            elevation: 12,
            child: SizedBox(
              width: 600,
              height: double.infinity,
              child: SafeArea(child: panel),
            ),
          ),
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: context.fomraPageBg,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
        ),
        builder: (ctx) =>
            FractionallySizedBox(heightFactor: 0.94, child: panel),
      );
    }
    if (mounted) setState(() {});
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
          action:
              FilledButton(onPressed: _load, child: const Text('Try again')),
        ),
      );
    }

    final narrow = MediaQuery.sizeOf(context).width < 560;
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
              style:
                  TextStyle(fontSize: 11.5, color: context.fomraTextTertiary)),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          width: narrow ? double.infinity : null,
          child: SegmentedButton<int>(
            key: const ValueKey('profit-stage'),
            segments: [
              ButtonSegment(
                  value: 1,
                  label: Text(narrow
                      ? 'Site visit terms'
                      : 'Stage 1 · Site visit terms')),
              ButtonSegment(
                  value: 2,
                  label: Text(narrow
                      ? 'Owner confirmed'
                      : 'Stage 2 · Owner confirmed')),
            ],
            selected: {_stage},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _stage = s.first),
          ),
        ),
      ],
    );

    if (_stage == 2 && _drafts[2] == null) {
      return AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header,
            const SizedBox(height: 16),
            Text('Has the land owner confirmed the terms?',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.fomraTextPrimary)),
            const SizedBox(height: 6),
            Text(
              'Stage 2 starts as a copy of stage 1. Change what the owner '
              'agreed to (land cost, advance, share…) and the sheet '
              'recalculates. Terms the team updates on the lead flow in too.',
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
      );
    }

    final term = LeadRate.of(widget.lead).term;
    final inputs = _inputsFor(_stage);
    final result = Profitability.compute(inputs);
    final suggestion = Profitability.suggestion(result, term: term);
    final stage1 = _stage == 2 && _drafts[1] != null
        ? Profitability.compute(_inputsFor(1))
        : null;
    final d = _draft!;
    final saved = _saved[_stage];

    final actions = Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.tonalIcon(
          key: const ValueKey('profit-edit'),
          onPressed: () => _openEditor(),
          icon: const Icon(Icons.tune_rounded, size: 18),
          label: const Text('Edit figures'),
        ),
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
          TextButton(onPressed: _discard, child: const Text('Discard')),
        Text(
          d.dirty
              ? 'Not saved yet'
              : saved == null
                  ? 'Automatic — nothing changed by hand'
                  : 'Saved by ${saved.updatedBy}'
                      '${saved.updatedAt == null ? '' : ' · ${DateFormat('d MMM, h:mm a').format(saved.updatedAt!)}'}',
          style: TextStyle(
              fontSize: 12,
              color: d.dirty ? AppColors.warning : context.fomraTextTertiary,
              fontWeight: d.dirty ? FontWeight.w600 : FontWeight.w400),
        ),
      ],
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 14),
          _Verdict(result: result, suggestion: suggestion, stage1: stage1),
          if (d.note.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Note: ${d.note.trim()}',
                style: TextStyle(
                    fontSize: 12.5,
                    fontStyle: FontStyle.italic,
                    color: context.fomraTextSecondary)),
          ],
          const SizedBox(height: 12),
          _KeyFigures(
            inputs: inputs,
            result: result,
            edited: d.overrides.keys.toSet(),
            extras: d.extras.length,
            onTap: () => _openEditor(),
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: _Summary(result: result),
            ),
          ),
          const SizedBox(height: 6),
          _CostBreakdown(result: result),
          _InvestmentBreakdown(result: result),
          const SizedBox(height: 10),
          actions,
        ],
      ),
    );
  }
}

// ── Formatting ───────────────────────────────────────────────────────────

final _inr = NumberFormat.decimalPattern('en_IN');

String _money(double v) =>
    '${v < 0 ? '−' : ''}₹${_inr.format(v.abs().round())}';

String _sqft(double v) => '${_inr.format(v.round())} sq ft';

String _plain(double v) {
  if (v == v.roundToDouble()) return _inr.format(v.round());
  return v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

/// "₹1.2 Cr" or "−₹45 L".
String formatRupeesSigned(double v) =>
    v < 0 ? '−${formatRupees(-v)}' : formatRupees(v);

Color _verdictColor(ProfitVerdict v) => switch (v) {
      ProfitVerdict.viable => AppColors.success,
      ProfitVerdict.marginal => AppColors.warning,
      ProfitVerdict.notViable => AppColors.error,
      ProfitVerdict.needsPrice => AppColors.info,
    };

IconData _verdictIcon(ProfitVerdict v) => switch (v) {
      ProfitVerdict.viable => Icons.check_circle_rounded,
      ProfitVerdict.marginal => Icons.error_outline_rounded,
      ProfitVerdict.notViable => Icons.cancel_rounded,
      ProfitVerdict.needsPrice => Icons.help_outline_rounded,
    };

String _ret(double? r) => r == null ? '—' : profitPct(r * 100, digits: 0);

// ── Summary pieces ───────────────────────────────────────────────────────

/// The verdict and what would make the terms work.
class _Verdict extends StatelessWidget {
  final ProfitResult result;
  final String suggestion;
  final ProfitResult? stage1;
  const _Verdict({required this.result, required this.suggestion, this.stage1});

  @override
  Widget build(BuildContext context) {
    final v = result.verdict;
    final c = _verdictColor(v);
    final s1 = stage1;
    return Container(
      key: const ValueKey('profit-verdict'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(_verdictIcon(v), color: c, size: 22),
              Text(v.label,
                  style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800, color: c)),
              if (result.hasPrice)
                Text(
                  '${_ret(result.returnMin)} of upfront at the min price · '
                  'needs ${profitPct(viableReturn * 100, digits: 0)}',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: context.fomraTextSecondary),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(suggestion,
              key: const ValueKey('profit-suggestion'),
              style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: context.fomraTextPrimary)),
          if (s1 != null && s1.hasPrice) ...[
            const SizedBox(height: 6),
            Text(
              'Stage 1 (site visit terms): ${s1.verdict.label} · '
              '${_ret(s1.returnMin)} of upfront → now ${_ret(result.returnMin)}',
              style: TextStyle(fontSize: 12, color: context.fomraTextSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// The figures that drive the result, as chips; tap one to edit.
class _KeyFigures extends StatelessWidget {
  final ProfitInputs inputs;
  final ProfitResult result;
  final Set<ProfitField> edited;
  final int extras;
  final VoidCallback onTap;

  const _KeyFigures({
    required this.inputs,
    required this.result,
    required this.edited,
    required this.extras,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final i = inputs;
    bool any(List<ProfitField> fs) => fs.any(edited.contains);
    final min = i[ProfitField.minPrice], max = i[ProfitField.maxPrice];
    final chips = <(IconData, String, bool)>[
      (
        Icons.landscape_outlined,
        '${_plain(i[ProfitField.acres])} acres',
        any([ProfitField.acres, ProfitField.landSqft])
      ),
      if (result.landCost > 0)
        (
          Icons.currency_rupee_rounded,
          'Land ${formatRupees(i[ProfitField.landRatePerAcre])}/acre',
          any([ProfitField.landRatePerAcre])
        ),
      if (i[ProfitField.freeMoney] > 0)
        (
          Icons.account_balance_wallet_outlined,
          'Free money ${formatRupees(i[ProfitField.freeMoney])}',
          any([ProfitField.freeMoney])
        ),
      if (i[ProfitField.refundableAdvance] > 0)
        (
          Icons.savings_outlined,
          'Refundable ${formatRupees(i[ProfitField.refundableAdvance])}',
          any([ProfitField.refundableAdvance])
        ),
      (
        Icons.sell_outlined,
        min <= 0
            ? 'Selling price needed'
            : 'Price ₹${_inr.format(min.round())}–${_inr.format(max.round())}/sq ft',
        any([ProfitField.minPrice, ProfitField.maxPrice])
      ),
      (
        Icons.grid_on_rounded,
        '${_plain(i[ProfitField.plottablePct])}% plottable · ${_sqft(result.saleableSqft)}',
        any([ProfitField.plottablePct])
      ),
      if (i[ProfitField.builderSharePct] < 100)
        (
          Icons.handshake_outlined,
          'Builder ${_plain(i[ProfitField.builderSharePct])}%',
          any([ProfitField.builderSharePct])
        ),
      (
        Icons.percent_rounded,
        '${_plain(i[ProfitField.interestPct])}% · ${_plain(i[ProfitField.interestYears])} yr',
        any([ProfitField.interestPct, ProfitField.interestYears])
      ),
      if (extras > 0)
        (
          Icons.add_circle_outline_rounded,
          '$extras extra cost${extras == 1 ? '' : 's'}',
          true
        ),
    ];
    return Wrap(
      key: const ValueKey('profit-key-figures'),
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (icon, label, isEdited) in chips)
          ActionChip(
            avatar: Icon(icon,
                size: 16,
                color: isEdited ? AppColors.warning : AppColors.primary),
            label: Text(label),
            labelStyle: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: context.fomraTextPrimary),
            side: BorderSide(
                color: isEdited
                    ? AppColors.warning.withValues(alpha: 0.6)
                    : context.fomraBorder),
            backgroundColor:
                isEdited ? AppColors.warning.withValues(alpha: 0.08) : null,
            visualDensity: VisualDensity.compact,
            onPressed: onTap,
          ),
      ],
    );
  }
}

/// Sale value, cost, profit and the share of the upfront investment, at
/// the minimum and maximum price.
class _Summary extends StatelessWidget {
  final ProfitResult result;
  const _Summary({required this.result});

  @override
  Widget build(BuildContext context) {
    final r = result;
    final i = r.inputs;
    final target = profitPct(viableReturn * 100, digits: 0);
    TextStyle num0({FontWeight w = FontWeight.w600, Color? c}) => TextStyle(
        fontSize: 13.5,
        fontWeight: w,
        color: c ?? context.fomraTextPrimary,
        fontFeatures: const [FontFeature.tabularFigures()]);
    Color? sign(double v) => v < 0 ? AppColors.error : null;
    Color? meets(double? ret) => ret == null
        ? null
        : ret >= viableReturn
            ? AppColors.success
            : ret < 0
                ? AppColors.error
                : AppColors.warning;
    TableRow row(String label, String a, String b,
            {bool bold = false, Color? ca, Color? cb, String? hint}) =>
        TableRow(children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                        color: context.fomraTextPrimary)),
                if (hint != null)
                  Text(hint,
                      style: TextStyle(
                          fontSize: 11, color: context.fomraTextTertiary)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(a,
                textAlign: TextAlign.right,
                style:
                    num0(w: bold ? FontWeight.w800 : FontWeight.w600, c: ca)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(b,
                textAlign: TextAlign.right,
                style:
                    num0(w: bold ? FontWeight.w800 : FontWeight.w600, c: cb)),
          ),
        ]);
    String price(double v) => v <= 0 ? '—' : '₹${_inr.format(v.round())}';
    return Container(
      key: const ValueKey('profit-summary'),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.fomraBorder),
      ),
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(1.5),
          1: FlexColumnWidth(1),
          2: FlexColumnWidth(1),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(children: [
            const SizedBox(),
            for (final h in ['Minimum', 'Maximum'])
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 2),
                child: Text(h,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: context.fomraTextTertiary)),
              ),
          ]),
          row('Selling price / sq ft', price(i[ProfitField.minPrice]),
              price(i[ProfitField.maxPrice])),
          row('Sale value', formatRupees(r.saleMin), formatRupees(r.saleMax)),
          row('Total cost', formatRupees(r.totalCost),
              formatRupees(r.totalCost),
              hint: 'incl. interest ${formatRupees(r.interest)}'),
          row('Profit', formatRupeesSigned(r.profitMin),
              formatRupeesSigned(r.profitMax),
              bold: true, ca: sign(r.profitMin), cb: sign(r.profitMax)),
          row('Profit ÷ upfront', _ret(r.returnMin), _ret(r.returnMax),
              bold: true,
              ca: meets(r.returnMin),
              cb: meets(r.returnMax),
              hint: 'Upfront ${formatRupees(r.investedAmount)} · '
                  'needs $target = ${formatRupees(r.targetProfit)}'),
        ],
      ),
    );
  }
}

/// A line that folds a table away.
class _Fold extends StatelessWidget {
  final String title;
  final String trailing;
  final List<Widget> children;
  final Key? tileKey;
  const _Fold({
    required this.title,
    required this.trailing,
    required this.children,
    this.tileKey,
  });

  @override
  Widget build(BuildContext context) => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        // Its own material: the card around it is coloured.
        child: Material(
          type: MaterialType.transparency,
          child: ExpansionTile(
            key: tileKey,
            tilePadding: const EdgeInsets.symmetric(horizontal: 4),
            childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            dense: true,
            title: Text(title,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.fomraTextPrimary)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(trailing,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: context.fomraTextSecondary)),
              const SizedBox(width: 4),
              Icon(Icons.expand_more_rounded,
                  size: 20, color: context.fomraTextTertiary),
            ]),
            children: children,
          ),
        ),
      );
}

Widget _line(BuildContext context, String label, String value,
        {bool bold = false, String? third}) =>
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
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
            width: 104,
            child: Text(third,
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontSize: 12.5,
                    color: context.fomraTextSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        SizedBox(
          width: 112,
          child: Text(value,
              textAlign: TextAlign.right,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                  color: context.fomraTextPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ]),
    );

class _CostBreakdown extends StatelessWidget {
  final ProfitResult result;
  const _CostBreakdown({required this.result});

  @override
  Widget build(BuildContext context) => _Fold(
        tileKey: const ValueKey('profit-costs'),
        title: 'Cost breakdown · ${result.costs.length} lines',
        trailing: formatRupees(result.totalCost),
        children: [
          for (final c in result.costs)
            _line(context, c.label, _money(c.amount)),
          Divider(height: 10, color: context.fomraBorder),
          _line(context, 'Total cost', _money(result.totalCost), bold: true),
        ],
      );
}

class _InvestmentBreakdown extends StatelessWidget {
  final ProfitResult result;
  const _InvestmentBreakdown({required this.result});

  @override
  Widget build(BuildContext context) {
    final r = result;
    return _Fold(
      tileKey: const ValueKey('profit-investment'),
      title: 'Upfront investment & interest',
      trailing: formatRupees(r.investedAmount),
      children: [
        Row(children: [
          const Expanded(child: SizedBox()),
          for (final (h, w) in [('Put in', 104.0), ('Interest', 112.0)])
            SizedBox(
              width: w,
              child: Text(h,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: 11.5, color: context.fomraTextTertiary)),
            ),
        ]),
        for (final (label, amount, interest) in r.investment)
          _line(context, label, _money(interest), third: _money(amount)),
        Divider(height: 10, color: context.fomraBorder),
        _line(context, 'Total', _money(r.interest),
            bold: true, third: _money(r.investedAmount)),
        _line(context, 'Upfront with interest', _money(r.investedWithInterest),
            bold: true),
      ],
    );
  }
}

// ── Edit panel ───────────────────────────────────────────────────────────

class _EditorPanel extends StatefulWidget {
  final int stage;
  final String term;
  final _StageDraft Function() draft;
  final ProfitInputs Function() inputs;
  final void Function(ProfitField, double?) onSet;
  final ValueChanged<List<ExtraCost>> onExtras;
  final ValueChanged<String> onNote;
  final String Function() newExtraId;

  const _EditorPanel({
    required this.stage,
    required this.term,
    required this.draft,
    required this.inputs,
    required this.onSet,
    required this.onExtras,
    required this.onNote,
    required this.newExtraId,
  });

  @override
  State<_EditorPanel> createState() => _EditorPanelState();
}

class _EditorPanelState extends State<_EditorPanel> {
  void _set(ProfitField f, double? v) {
    widget.onSet(f, v);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft();
    final inputs = widget.inputs();
    final r = Profitability.compute(inputs);
    final c = _verdictColor(r.verdict);
    Widget row(ProfitField f, {String? note}) => _FieldRow(
          key: ValueKey('profit-${f.key}-${widget.stage}'),
          field: f,
          value: inputs[f],
          source: inputs.sources[f] ?? '',
          edited: d.overrides.containsKey(f),
          note: note,
          onChanged: (v) => _set(f, v),
          onReset: () => _set(f, null),
        );

    final live = Container(
      key: const ValueKey('profit-live'),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        border: Border(bottom: BorderSide(color: c.withValues(alpha: 0.4))),
      ),
      child: Row(children: [
        Icon(_verdictIcon(r.verdict), color: c, size: 22),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${r.verdict.label} · stage ${widget.stage}',
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800, color: c)),
              Text(
                r.hasPrice
                    ? 'Profit ${formatRupeesSigned(r.profitMin)} at the min price = '
                        '${_ret(r.returnMin)} of ${formatRupees(r.investedAmount)} '
                        'upfront (needs ${profitPct(viableReturn * 100, digits: 0)})'
                    : 'Type a selling price to see the result',
                style:
                    TextStyle(fontSize: 12.5, color: context.fomraTextPrimary),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Done',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
        ),
      ]),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        live,
        Expanded(
          child: ListView(
            key: const ValueKey('profit-editor-list'),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            children: [
              _Section(title: 'Land & selling price', children: [
                row(ProfitField.acres),
                row(ProfitField.landSqft),
                row(ProfitField.plottablePct,
                    note: 'Saleable ${_sqft(r.saleableSqft)}'),
                row(ProfitField.minPrice),
                row(ProfitField.maxPrice),
                row(ProfitField.builderSharePct),
              ]),
              const SizedBox(height: 12),
              _Section(
                  title:
                      'Terms${widget.term.isEmpty ? '' : ' · ${widget.term}'}',
                  children: [
                    row(ProfitField.landRatePerAcre,
                        note: 'Total land cost ${_money(r.landCost)}'),
                    row(ProfitField.freeMoney),
                    row(ProfitField.refundableAdvance),
                    row(ProfitField.advanceYears),
                  ]),
              const SizedBox(height: 12),
              _Section(title: 'Costs', children: [
                row(ProfitField.registrationPct),
                row(ProfitField.approvalPerAcre),
                row(ProfitField.developmentPerAcre),
                row(ProfitField.conversionPerAcre),
                row(ProfitField.marketingPerSqft),
                row(ProfitField.brokeragePct),
              ]),
              const SizedBox(height: 12),
              _Section(
                title: 'Interest & what is paid up front',
                subtitle: 'Interest runs on the share of each cost paid '
                    'before sales come in — that share is the upfront '
                    'investment.',
                children: [
                  row(ProfitField.interestPct),
                  row(ProfitField.interestYears),
                  row(ProfitField.approvalInterestPct),
                  row(ProfitField.developmentInterestPct),
                  row(ProfitField.marketingInterestPct),
                  row(ProfitField.conversionInterestPct),
                ],
              ),
              const SizedBox(height: 12),
              _Section(title: 'Extra costs for this site', children: [
                _ExtraCostsEditor(
                  key: ValueKey('extras-${widget.stage}'),
                  extras: d.extras,
                  onChanged: (list) {
                    widget.onExtras(list);
                    setState(() {});
                  },
                  newId: widget.newExtraId,
                ),
              ]),
              const SizedBox(height: 12),
              _Section(title: 'Notes', children: [
                TextFormField(
                  key: ValueKey('profit-note-${widget.stage}'),
                  initialValue: d.note,
                  maxLines: 3,
                  minLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'What the owner agreed, why a cost changed…',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: widget.onNote,
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;
  const _Section({required this.title, required this.children, this.subtitle});

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: context.fomraTextPrimary)),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(subtitle!,
                  style: TextStyle(
                      fontSize: 11.5, color: context.fomraTextTertiary)),
            ],
            const SizedBox(height: 6),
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
    final short =
        _isMoney && widget.value >= 100000 ? formatRupees(widget.value) : '';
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
              color: widget.edited
                  ? AppColors.warning
                  : context.fomraTextTertiary),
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

class _ExtraCostRow extends StatefulWidget {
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
  State<_ExtraCostRow> createState() => _ExtraCostRowState();
}

class _ExtraCostRowState extends State<_ExtraCostRow> {
  late final _pct =
      TextEditingController(text: _plain(widget.cost.interestPct));

  @override
  void dispose() {
    _pct.dispose();
    super.dispose();
  }

  void _setPct(double v) {
    final clamped = v.clamp(0, 100).toDouble();
    _pct.text = _plain(clamped);
    widget.onChanged(widget.cost.copyWith(interestPct: clamped));
  }

  @override
  Widget build(BuildContext context) {
    final cost = widget.cost;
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
                onChanged: (v) => widget.onChanged(cost.copyWith(label: v)),
              ),
            ),
            IconButton(
              tooltip: 'Remove',
              onPressed: widget.onRemove,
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
                onChanged: (b) => b == null
                    ? null
                    : widget.onChanged(cost.copyWith(basis: b)),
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
                  onChanged: (t) => widget.onChanged(cost.copyWith(
                      value: double.tryParse(
                              t.replaceAll(RegExp(r'[^0-9.]'), '')) ??
                          0)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text('Paid up front (interest is charged on this share)',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.fomraTextSecondary)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final p in const [0.0, 25.0, 50.0, 100.0])
                ChoiceChip(
                  label: Text(p == 0 ? 'None' : '${p.round()}%'),
                  selected: cost.interestPct == p,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _setPct(p),
                ),
              SizedBox(
                width: 84,
                child: TextField(
                  key: ValueKey('extra-pct-${cost.id}'),
                  controller: _pct,
                  textAlign: TextAlign.right,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))
                  ],
                  decoration: const InputDecoration(
                    isDense: true,
                    suffixText: '%',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (t) {
                    final v = double.tryParse(t);
                    if (v != null) {
                      widget.onChanged(cost.copyWith(
                          interestPct: v.clamp(0, 100).toDouble()));
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
