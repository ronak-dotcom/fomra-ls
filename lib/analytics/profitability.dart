import 'dart:math' as math;

import '../models/competitor_project.dart';
import '../models/land_lead.dart';
import '../utils/competitor_analysis.dart';
import '../utils/lead_location_parser.dart';
import '../utils/lead_rate.dart';
import '../widgets/terms_deal_selector.dart';

/// Layout profitability, worked the way the team's site sheets are
/// ("Profitability Analysis Report (Layout)" — Tirur, Sogandi,
/// Pidarithangal, Suguvachatram):
///
/// - Sale value = land sq ft × plottable share × selling price × builder
///   share, at a minimum and a maximum price.
/// - Costs = free money + registration + approval + development + conversion
///   + sales & marketing + brokerage + interest + the balance land cost
///   (paid from sales) + any extra cost lines.
/// - Interest (24% a year) is charged on what is paid before sales come in:
///   approval in full, half the development, a quarter of the marketing and
///   each extra line's own share, over the interest time frame; free money +
///   registration and any refundable advance, over the advance duration.
///   Those shares are the upfront investment.
/// - Viable when the profit at the minimum price is at least 75% of the
///   upfront investment (₹4 Cr put in → ₹3 Cr profit).

/// Every figure on the sheet the team can change. Percentages are stored as
/// percentages (60 = 60%).
enum ProfitField {
  acres,
  landSqft,
  plottablePct,
  builderSharePct,
  minPrice,
  maxPrice,
  landRatePerAcre,
  freeMoney,
  refundableAdvance,
  advanceYears,
  interestYears,
  interestPct,
  registrationPct,
  approvalPerAcre,
  developmentPerAcre,
  conversionPerAcre,
  marketingPerSqft,
  brokeragePct,
  approvalInterestPct,
  developmentInterestPct,
  marketingInterestPct,
  conversionInterestPct,
}

enum ProfitUnit { acres, sqft, percent, rupeesPerSqft, rupeesPerAcre, rupees, years }

extension ProfitFieldX on ProfitField {
  String get label => switch (this) {
        ProfitField.acres => 'Property area',
        ProfitField.landSqft => 'Land area',
        ProfitField.plottablePct => 'Plottable area (F.S.I.)',
        ProfitField.builderSharePct => 'Builder share',
        ProfitField.minPrice => 'Minimum selling price',
        ProfitField.maxPrice => 'Maximum selling price',
        ProfitField.landRatePerAcre => 'Land cost per acre',
        ProfitField.freeMoney => 'Free money',
        ProfitField.refundableAdvance => 'Refundable advance',
        ProfitField.advanceYears => 'Free money / advance duration',
        ProfitField.interestYears => 'Interest time frame',
        ProfitField.interestPct => 'Interest',
        ProfitField.registrationPct => 'Registration charges',
        ProfitField.approvalPerAcre => 'Approval cost',
        ProfitField.developmentPerAcre => 'Development cost',
        ProfitField.conversionPerAcre => 'Conversion cost',
        ProfitField.marketingPerSqft => 'Sales & marketing',
        ProfitField.brokeragePct => 'Brokerage',
        ProfitField.approvalInterestPct => 'Approval paid up front',
        ProfitField.developmentInterestPct => 'Development paid up front',
        ProfitField.marketingInterestPct => 'Marketing paid up front',
        ProfitField.conversionInterestPct => 'Conversion paid up front',
      };

  ProfitUnit get unit => switch (this) {
        ProfitField.acres => ProfitUnit.acres,
        ProfitField.landSqft => ProfitUnit.sqft,
        ProfitField.plottablePct ||
        ProfitField.builderSharePct ||
        ProfitField.interestPct ||
        ProfitField.registrationPct ||
        ProfitField.brokeragePct ||
        ProfitField.approvalInterestPct ||
        ProfitField.developmentInterestPct ||
        ProfitField.marketingInterestPct ||
        ProfitField.conversionInterestPct =>
          ProfitUnit.percent,
        ProfitField.minPrice ||
        ProfitField.maxPrice ||
        ProfitField.marketingPerSqft =>
          ProfitUnit.rupeesPerSqft,
        ProfitField.landRatePerAcre ||
        ProfitField.approvalPerAcre ||
        ProfitField.developmentPerAcre ||
        ProfitField.conversionPerAcre =>
          ProfitUnit.rupeesPerAcre,
        ProfitField.freeMoney || ProfitField.refundableAdvance => ProfitUnit.rupees,
        ProfitField.advanceYears || ProfitField.interestYears => ProfitUnit.years,
      };

  /// Stored key (kept stable: saved sheets refer to it).
  String get key => name;

  static ProfitField? fromKey(String k) {
    for (final f in ProfitField.values) {
      if (f.key == k) return f;
    }
    return null;
  }
}

/// How an extra cost line is counted.
enum ExtraCostBasis { total, perAcre, perSqft }

extension ExtraCostBasisX on ExtraCostBasis {
  String get label => switch (this) {
        ExtraCostBasis.total => 'Total ₹',
        ExtraCostBasis.perAcre => '₹ per acre',
        ExtraCostBasis.perSqft => '₹ per sq ft (saleable)',
      };
}

/// A cost the standard sheet doesn't have ("Compound wall", "EB line"…).
class ExtraCost {
  final String id;
  final String label;
  final ExtraCostBasis basis;
  final double value;

  /// How much of it is paid before sales come in (0–100%): that part is
  /// upfront investment and carries interest, like approval (100%),
  /// development (50%) and marketing (25%).
  final double interestPct;

  const ExtraCost({
    required this.id,
    required this.label,
    this.basis = ExtraCostBasis.total,
    this.value = 0,
    this.interestPct = 0,
  });

  ExtraCost copyWith({
    String? label,
    ExtraCostBasis? basis,
    double? value,
    double? interestPct,
  }) =>
      ExtraCost(
        id: id,
        label: label ?? this.label,
        basis: basis ?? this.basis,
        value: value ?? this.value,
        interestPct: interestPct ?? this.interestPct,
      );

  double amountFor({required double acres, required double saleableSqft}) =>
      switch (basis) {
        ExtraCostBasis.total => value,
        ExtraCostBasis.perAcre => value * acres,
        ExtraCostBasis.perSqft => value * saleableSqft,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'basis': basis.name,
        'value': value,
        'interest_pct': interestPct,
      };

  factory ExtraCost.fromJson(Map<String, dynamic> j) => ExtraCost(
        id: (j['id'] ?? '').toString(),
        label: (j['label'] ?? '').toString(),
        basis: ExtraCostBasis.values
                .where((b) => b.name == j['basis'])
                .firstOrNull ??
            ExtraCostBasis.total,
        value: (j['value'] as num?)?.toDouble() ?? 0,
        // Older saves had a yes/no "interest" (meaning all of it).
        interestPct: (j['interest_pct'] as num?)?.toDouble() ??
            (j['interest'] == true ? 100 : 0),
      );
}

/// The profit the terms must give at the minimum price, as a share of the
/// upfront investment, to be viable (₹4 Cr put in → ₹3 Cr profit).
const viableReturn = 0.75;

/// The sheet's figures, with where each automatic one came from.
class ProfitInputs {
  final Map<ProfitField, double> values;

  /// Why an automatic figure is what it is ("Rate per Acre in the terms").
  final Map<ProfitField, String> sources;
  final List<ExtraCost> extras;

  /// The figures the team changed by hand (the rest follow the lead's terms
  /// and the competitor data as they change).
  final Set<ProfitField> edited;

  const ProfitInputs({
    required this.values,
    this.sources = const {},
    this.extras = const [],
    this.edited = const {},
  });

  double operator [](ProfitField f) => values[f] ?? 0;

  /// The same sheet with some figures changed.
  ProfitInputs withValues(Map<ProfitField, double> changes) => ProfitInputs(
        values: {...values, ...changes},
        sources: sources,
        extras: extras,
        edited: edited,
      );
}

class ProfitLine {
  final String label;
  final double amount;
  const ProfitLine(this.label, this.amount);
}

enum ProfitVerdict { viable, marginal, notViable, needsPrice }

extension ProfitVerdictX on ProfitVerdict {
  String get label => switch (this) {
        ProfitVerdict.viable => 'Viable',
        ProfitVerdict.marginal => 'Marginal',
        ProfitVerdict.notViable => 'Not viable',
        ProfitVerdict.needsPrice => 'Selling price needed',
      };
}

class ProfitResult {
  final ProfitInputs inputs;
  final double landSqft;
  final double saleableSqft;
  final double landCost;

  /// Costing details, in the sheet's order (1–8 and extra lines).
  final List<ProfitLine> costs;
  final double totalCost;
  final double interest;

  /// Investment calculation: what is put in up front (before sales), and
  /// its interest.
  final List<(String, double, double)> investment;
  final double investedAmount;
  final double investedWithInterest;

  final double saleMin;
  final double saleMax;
  final double profitMin;
  final double profitMax;

  /// Profit ÷ upfront investment, at the minimum / maximum price.
  final double? returnMin;
  final double? returnMax;

  /// The profit needed for a viable verdict (75% of the upfront investment).
  double get targetProfit => investedAmount * viableReturn;

  const ProfitResult({
    required this.inputs,
    required this.landSqft,
    required this.saleableSqft,
    required this.landCost,
    required this.costs,
    required this.totalCost,
    required this.interest,
    required this.investment,
    required this.investedAmount,
    required this.investedWithInterest,
    required this.saleMin,
    required this.saleMax,
    required this.profitMin,
    required this.profitMax,
    required this.returnMin,
    required this.returnMax,
  });

  bool get hasPrice => inputs[ProfitField.minPrice] > 0;

  ProfitVerdict get verdict {
    if (!hasPrice) return ProfitVerdict.needsPrice;
    final r = returnMin;
    if (profitMin < 0 || r == null || r < 0) return ProfitVerdict.notViable;
    if (r >= viableReturn) return ProfitVerdict.viable;
    return ProfitVerdict.marginal;
  }
}

abstract final class Profitability {
  /// Works the sheet out from its figures.
  static ProfitResult compute(ProfitInputs i) {
    final acres = i[ProfitField.acres];
    final landSqft = i[ProfitField.landSqft];
    final saleable = landSqft * i[ProfitField.plottablePct] / 100;
    final share = i[ProfitField.builderSharePct] / 100;
    final r = i[ProfitField.interestPct] / 100;
    final t = i[ProfitField.interestYears];
    final tf = i[ProfitField.advanceYears];

    final landCost = i[ProfitField.landRatePerAcre] * acres;
    final freeMoney = i[ProfitField.freeMoney];
    final refundable = i[ProfitField.refundableAdvance];
    final registration = landCost * i[ProfitField.registrationPct] / 100;
    final approval = acres * i[ProfitField.approvalPerAcre];
    final development = acres * i[ProfitField.developmentPerAcre];
    final conversion = acres * i[ProfitField.conversionPerAcre];
    final marketing = saleable * i[ProfitField.marketingPerSqft];
    final brokerage = landCost * i[ProfitField.brokeragePct] / 100;
    final balanceLand = math.max(0.0, landCost - freeMoney);
    final extras = [
      for (final e in i.extras)
        (e, e.amountFor(acres: acres, saleableSqft: saleable)),
    ];

    double upfront(ProfitField f) => i[f] / 100;
    String pctOf(double v) => _pct(v, digits: 0);
    final investment = <(String, double, double)>[
      if (refundable > 0) ('Refundable advance', refundable, refundable * r * tf),
      for (final (label, amount, f) in [
        ('approval', approval, ProfitField.approvalInterestPct),
        ('development cost', development, ProfitField.developmentInterestPct),
        ('sales & marketing', marketing, ProfitField.marketingInterestPct),
        ('conversion', conversion, ProfitField.conversionInterestPct),
      ])
        if (amount != 0 && upfront(f) > 0)
          ('On $label @ ${pctOf(i[f])}', amount * upfront(f),
              amount * upfront(f) * r * t),
      ('Free money + registration', freeMoney + registration,
          (freeMoney + registration) * r * tf),
      for (final (e, amount) in extras)
        if (e.interestPct > 0 && amount != 0)
          ('On ${e.label.trim().isEmpty ? 'extra cost' : e.label.trim()} @ '
                  '${pctOf(e.interestPct)}',
              amount * e.interestPct / 100,
              amount * e.interestPct / 100 * r * t),
    ];
    final invested = investment.fold(0.0, (s, x) => s + x.$2);
    final interest = investment.fold(0.0, (s, x) => s + x.$3);

    String per(ProfitField f, String unit) {
      final v = i[f];
      return v == 0 ? '' : ' @ ${formatRupees(v)}$unit';
    }

    final costs = <ProfitLine>[
      ProfitLine('Free money', freeMoney),
      ProfitLine(
          'Registration charges @ ${_pct(i[ProfitField.registrationPct])}',
          registration),
      ProfitLine('Approval cost${per(ProfitField.approvalPerAcre, '/acre')}',
          approval),
      ProfitLine(
          'Development cost${per(ProfitField.developmentPerAcre, '/acre')}',
          development),
      if (conversion > 0)
        ProfitLine(
            'Conversion cost${per(ProfitField.conversionPerAcre, '/acre')}',
            conversion),
      ProfitLine(
          'Sales & marketing${per(ProfitField.marketingPerSqft, '/sq ft')}',
          marketing),
      ProfitLine('Brokerage @ ${_pct(i[ProfitField.brokeragePct])}', brokerage),
      ProfitLine('Interest on cost @ ${_pct(i[ProfitField.interestPct])} p.a.',
          interest),
      ProfitLine('Land cost (excluding free money)', balanceLand),
      for (final (e, amount) in extras)
        ProfitLine(e.label.trim().isEmpty ? 'Extra cost' : e.label.trim(),
            amount),
    ];
    final totalCost = costs.fold(0.0, (s, c) => s + c.amount);

    final saleMin = saleable * i[ProfitField.minPrice] * share;
    final saleMax = saleable * i[ProfitField.maxPrice] * share;
    final profitMin = saleMin - totalCost;
    final profitMax = saleMax - totalCost;
    final withInterest = invested + interest;

    return ProfitResult(
      inputs: i,
      landSqft: landSqft,
      saleableSqft: saleable,
      landCost: landCost,
      costs: costs,
      totalCost: totalCost,
      interest: interest,
      investment: investment,
      investedAmount: invested,
      investedWithInterest: withInterest,
      saleMin: saleMin,
      saleMax: saleMax,
      profitMin: profitMin,
      profitMax: profitMax,
      returnMin: invested > 0 ? profitMin / invested : null,
      returnMax: invested > 0 ? profitMax / invested : null,
    );
  }

  /// The highest land cost per acre that still gives [target] at the
  /// minimum price, with free money kept the same share of the land cost.
  /// Null when even free land wouldn't, or there is no land cost to vary.
  static double? maxLandRateFor(ProfitInputs i, {double target = viableReturn}) {
    final rate = i[ProfitField.landRatePerAcre];
    if (i[ProfitField.acres] <= 0 || i[ProfitField.minPrice] <= 0) return null;
    final landCost = rate * i[ProfitField.acres];
    final fmShare = landCost > 0 ? i[ProfitField.freeMoney] / landCost : 1.0;
    ProfitInputs at(double perAcre) => i.withValues({
          ProfitField.landRatePerAcre: perAcre,
          ProfitField.freeMoney: perAcre * i[ProfitField.acres] * fmShare,
        });
    bool ok(double perAcre) =>
        (compute(at(perAcre)).returnMin ?? -1) >= target;
    if (!ok(0)) return null;
    var lo = 0.0, hi = math.max(rate * 4, 1e9);
    if (ok(hi)) return hi;
    for (var n = 0; n < 60; n++) {
      final mid = (lo + hi) / 2;
      if (ok(mid)) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// The lowest selling price per sq ft that gives [target] with these
  /// terms. Null when no price would (nothing to sell).
  static double? minPriceFor(ProfitInputs i, {double target = viableReturn}) {
    if (i[ProfitField.landSqft] <= 0 ||
        i[ProfitField.plottablePct] <= 0 ||
        i[ProfitField.builderSharePct] <= 0) {
      return null;
    }
    bool ok(double p) => (compute(i.withValues({
              ProfitField.minPrice: p,
              ProfitField.maxPrice: math.max(p, i[ProfitField.maxPrice]),
            })).returnMin ??
            -1) >=
        target;
    var lo = 0.0, hi = 100000.0;
    if (!ok(hi)) return null;
    for (var n = 0; n < 50; n++) {
      final mid = (lo + hi) / 2;
      if (ok(mid)) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return hi;
  }

  /// Joint Venture: the smallest builder share (%) that gives [target] at
  /// the minimum price. Null when even 100% wouldn't.
  static double? minBuilderShareFor(ProfitInputs i,
      {double target = viableReturn}) {
    if (i[ProfitField.minPrice] <= 0) return null;
    bool ok(double pct) =>
        (compute(i.withValues({ProfitField.builderSharePct: pct})).returnMin ??
            -1) >=
        target;
    if (!ok(100)) return null;
    var lo = 0.0, hi = 100.0;
    for (var n = 0; n < 40; n++) {
      final mid = (lo + hi) / 2;
      if (ok(mid)) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return hi;
  }

  /// The suggestion for management, in plain words.
  static String suggestion(ProfitResult r, {required String term}) {
    final i = r.inputs;
    if (!r.hasPrice) {
      return 'No nearby layout has a price yet. Type the selling price you '
          'expect (or add competitor projects) to see whether these terms '
          'work.';
    }
    final low = formatRupees(i[ProfitField.minPrice]);
    final up = formatRupees(r.investedAmount);
    final need = formatRupees(r.targetProfit);
    final pctMin = _pct((r.returnMin ?? 0) * 100, digits: 0);
    final target = _pct(viableReturn * 100, digits: 0);
    final jv = term == 'Joint Venture' || r.landCost <= 0;

    final fix = <String>[];
    if (jv) {
      final share = minBuilderShareFor(i);
      if (share != null && share > i[ProfitField.builderSharePct] + 0.05) {
        fix.add('a builder share of at least ${_pct(share, digits: 0)}');
      } else if (share != null) {
        fix.add('a builder share down to ${_pct(share, digits: 0)} still works');
      }
    } else {
      final rate = maxLandRateFor(i);
      final now = i[ProfitField.landRatePerAcre];
      if (rate != null) {
        fix.add(rate >= now
            ? 'land up to ${formatRupees(rate)}/acre still meets $target'
            : 'land at most ${formatRupees(rate)}/acre '
                '(now ${formatRupees(now)})');
      }
    }
    final price = minPriceFor(i);
    if (price != null && r.verdict != ProfitVerdict.viable) {
      fix.add('plots selling at ${formatRupees(price)}+/sq ft');
    }

    switch (r.verdict) {
      case ProfitVerdict.viable:
        return 'Viable: at $low/sq ft the profit is '
            '${formatRupees(r.profitMin)}, $pctMin of the $up put in up front '
            '(needs $target, $need). '
            '${fix.isEmpty ? '' : '${_cap(fix.first)}.'}';
      case ProfitVerdict.marginal:
        return 'Marginal: at $low/sq ft the profit is '
            '${formatRupees(r.profitMin)}, only $pctMin of the $up put in up '
            'front (needs $target, $need). For that we need '
            '${fix.isEmpty ? 'better terms' : fix.join(', or ')}.';
      case ProfitVerdict.notViable:
        return 'Not viable: a loss of ${formatRupees(-r.profitMin)} at '
            '$low/sq ft on $up put in up front. For a $target profit ($need) '
            'we need ${fix.isEmpty ? 'much better terms' : fix.join(', or ')}.';
      case ProfitVerdict.needsPrice:
        return '';
    }
  }

  // ── Automatic figures ─────────────────────────────────────────────────

  /// Standard costs on the site sheets.
  static const defaults = <ProfitField, double>{
    ProfitField.plottablePct: 60,
    ProfitField.builderSharePct: 100,
    ProfitField.advanceYears: 1,
    ProfitField.interestYears: 1,
    ProfitField.interestPct: 24,
    ProfitField.registrationPct: 9,
    ProfitField.approvalPerAcre: 2500000,
    ProfitField.developmentPerAcre: 4000000,
    ProfitField.conversionPerAcre: 0,
    ProfitField.marketingPerSqft: 220,
    ProfitField.brokeragePct: 1,
    ProfitField.approvalInterestPct: 100,
    ProfitField.developmentInterestPct: 50,
    ProfitField.marketingInterestPct: 25,
    ProfitField.conversionInterestPct: 100,
  };

  /// The sheet's figures from the lead's terms (as typed at the site visit,
  /// and as revised after the owner confirms) and the nearby competitors,
  /// then the team's own changes on top.
  static ProfitInputs autoInputs(
    LandLead lead, {
    required List<CompetitorProject> competitors,
    Map<ProfitField, double> overrides = const {},
    List<ExtraCost> extras = const [],
  }) {
    final v = <ProfitField, double>{...defaults};
    final src = <ProfitField, String>{
      for (final f in defaults.keys) f: 'Standard on the site sheets',
    };

    // Land.
    final sqft = parseLandExtentSqft(lead.landExtent) ?? 0;
    v[ProfitField.acres] = sqft / 43560;
    v[ProfitField.landSqft] = sqft;
    src[ProfitField.acres] =
        sqft > 0 ? 'Land extent on the lead (${lead.landExtent.trim()})' : 'Land extent not given';
    src[ProfitField.landSqft] = 'Property area × 43,560';

    // Terms.
    final rate = LeadRate.of(lead);
    final parsed = parseTermsDeal(lead.accessDetails);
    final config = rate.term.isEmpty ? null : dealConfigByTitle(rate.term);
    final fields = config == null
        ? const <String, String>{}
        : parsed.fields[config.id] ?? const <String, String>{};
    final advance = parseRupeeAmount(fields['advance_amount'] ?? '');
    final termLabel = rate.term.isEmpty ? 'No term on the lead' : rate.term;

    double landRate = 0;
    double freeMoney = 0;
    double refundable = 0;
    switch (rate.term) {
      case 'Joint Venture':
        v[ProfitField.registrationPct] = 0;
        src[ProfitField.registrationPct] = 'Joint Venture: no land purchase';
        final share = _builderShare(fields['sharing_ratio'] ?? '');
        if (share != null) {
          v[ProfitField.builderSharePct] = share;
          src[ProfitField.builderSharePct] =
              'Sharing ratio ${fields['sharing_ratio']!.trim()} (owner first)';
        } else {
          v[ProfitField.builderSharePct] = 50;
          src[ProfitField.builderSharePct] =
              'Sharing ratio not clear: 50% assumed';
        }
        final refundableType =
            (fields['advance_type'] ?? '').toLowerCase().contains('refund');
        if (advance != null) {
          if (refundableType) {
            refundable = advance;
          } else {
            freeMoney = advance;
          }
        }
      case 'Marketing':
        // We sell the plots and pay the owner per sq ft as they sell.
        final saleableTyped =
            _number(fields['total_saleable_area'] ?? '');
        if (saleableTyped != null && sqft > 0 && saleableTyped <= sqft) {
          v[ProfitField.plottablePct] = saleableTyped / sqft * 100;
          src[ProfitField.plottablePct] =
              'Total Saleable Area in the terms ÷ land area';
        }
        final ownerRate = rate.plotRatePerSqft;
        if (ownerRate != null) {
          landRate = ownerRate * 43560 * v[ProfitField.plottablePct]! / 100;
          src[ProfitField.landRatePerAcre] =
              'Marketing: owner paid ${formatRupees(ownerRate)}/sq ft on the saleable area';
        }
        v[ProfitField.registrationPct] = 0;
        src[ProfitField.registrationPct] = 'Marketing: no land purchase';
        if (advance != null) refundable = advance;
      default:
        // Outright Purchase / Deferred Payment / older terms: priced by rate.
        landRate = rate.perAcre ?? 0;
        if (rate.perAcre != null) {
          src[ProfitField.landRatePerAcre] = rate.perSqft != null
              ? 'Rate ${formatRupees(rate.perSqft!)}/sq ft in the terms × 43,560'
              : 'Rate per Acre in the terms (${rate.typed})';
        }
        final landCost = landRate * v[ProfitField.acres]!;
        if (rate.term == 'Deferred Payment' && advance != null) {
          freeMoney = math.min(advance, landCost > 0 ? landCost : advance);
          src[ProfitField.freeMoney] = 'Advance Amount in the terms';
        } else {
          freeMoney = landCost;
          src[ProfitField.freeMoney] =
              'Full land cost paid up front — change it if part is paid later';
        }
    }
    v[ProfitField.landRatePerAcre] = landRate;
    src.putIfAbsent(ProfitField.landRatePerAcre,
        () => landRate == 0 ? '$termLabel: no land cost' : termLabel);
    v[ProfitField.freeMoney] = freeMoney;
    src.putIfAbsent(
        ProfitField.freeMoney,
        () => freeMoney > 0
            ? 'Advance Amount in the terms (free money)'
            : 'None in the terms');
    v[ProfitField.refundableAdvance] = refundable;
    src[ProfitField.refundableAdvance] =
        refundable > 0 ? 'Advance Amount in the terms (refundable)' : 'None in the terms';

    // Selling price and pace from nearby plotted layouts.
    final nearby = nearbyCompetitors(lead, competitors, radiusKm: 5);
    final prices = priceSummary(nearby.map((n) => n.project));
    if (prices != null) {
      final n = prices.used.length;
      final from = '$n nearby layout${n == 1 ? '' : 's'} with a price';
      v[ProfitField.minPrice] = prices.low.roundToDouble();
      v[ProfitField.maxPrice] = prices.high.roundToDouble();
      src[ProfitField.minPrice] = 'Low (25%) of $from';
      src[ProfitField.maxPrice] = 'High (75%) of $from';
      final acres = v[ProfitField.acres]!;
      final plots = acres > 0 ? prices.plotsFor(acres) : 0;
      final months = plots > 0 ? prices.monthsToSell(plots) : null;
      if (months != null) {
        final years = (months / 6).ceil() / 2; // to the half year
        final t = years.clamp(1.0, 3.0);
        v[ProfitField.interestYears] = t;
        v[ProfitField.advanceYears] = t;
        final pace = prices.plotsPerMonth!.toStringAsFixed(1);
        src[ProfitField.interestYears] =
            'About $plots plots at $pace a month nearby ≈ ${months.round()} months to sell';
        src[ProfitField.advanceYears] = src[ProfitField.interestYears]!;
      }
    } else {
      v[ProfitField.minPrice] = 0;
      v[ProfitField.maxPrice] = 0;
      src[ProfitField.minPrice] = 'No nearby layout with a price — type it';
      src[ProfitField.maxPrice] = src[ProfitField.minPrice]!;
    }

    // The team's own figures win.
    final edited = <ProfitField>{};
    overrides.forEach((f, value) {
      if (v[f] != value) edited.add(f);
      v[f] = value;
    });
    // Land area follows the acres unless typed.
    if (overrides.containsKey(ProfitField.acres) &&
        !overrides.containsKey(ProfitField.landSqft)) {
      v[ProfitField.landSqft] = v[ProfitField.acres]! * 43560;
    }
    if (v[ProfitField.maxPrice]! < v[ProfitField.minPrice]!) {
      v[ProfitField.maxPrice] = v[ProfitField.minPrice]!;
    }
    return ProfitInputs(values: v, sources: src, extras: extras, edited: edited);
  }

  /// Owner : developer → the developer's share in %. "(owner)65:35(develop)"
  /// → 35, "60/40" → 40. Null when it can't be read.
  static double? _builderShare(String ratio) {
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*[:/]\s*(\d+(?:\.\d+)?)').firstMatch(ratio);
    if (m == null) return null;
    final owner = double.parse(m.group(1)!);
    final dev = double.parse(m.group(2)!);
    if (owner + dev <= 0) return null;
    return dev / (owner + dev) * 100;
  }

  static double? _number(String t) {
    final m = RegExp(r'\d+(?:\.\d+)?').firstMatch(t.replaceAll(',', ''));
    return m == null ? null : double.tryParse(m.group(0)!);
  }

  static String _cap(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// "24%", "2.5%".
String _pct(double v, {int digits = 1}) {
  final s = v.toStringAsFixed(digits);
  return '${s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s}%';
}

/// "24%" for the UI.
String profitPct(double v, {int digits = 1}) => _pct(v, digits: digits);
