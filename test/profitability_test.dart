import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/analytics/profitability.dart';
import 'package:fomra_ls/models/land_lead.dart';

ProfitInputs _sheet({
  required double acres,
  double? landSqft,
  required double fsi,
  required double min,
  required double max,
  required double landCost,
  required double freeMoney,
  double years = 1,
  double advanceYears = 1,
  required double regPct,
  required double approval,
  required double development,
  required double marketing,
  double brokeragePct = 1,
  double builderShare = 100,
  List<ExtraCost> extras = const [],
}) =>
    ProfitInputs(values: {
      ProfitField.acres: acres,
      ProfitField.landSqft: landSqft ?? acres * 43560,
      ProfitField.plottablePct: fsi * 100,
      ProfitField.builderSharePct: builderShare,
      ProfitField.minPrice: min,
      ProfitField.maxPrice: max,
      ProfitField.landRatePerAcre: landCost / acres,
      ProfitField.freeMoney: freeMoney,
      ProfitField.refundableAdvance: 0,
      ProfitField.advanceYears: advanceYears,
      ProfitField.interestYears: years,
      ProfitField.interestPct: 24,
      ProfitField.registrationPct: regPct,
      ProfitField.approvalPerAcre: approval,
      ProfitField.developmentPerAcre: development,
      ProfitField.conversionPerAcre: 0,
      ProfitField.marketingPerSqft: marketing,
      ProfitField.brokeragePct: brokeragePct,
      ProfitField.approvalInterestPct: 100,
      ProfitField.developmentInterestPct: 50,
      ProfitField.marketingInterestPct: 25,
      ProfitField.conversionInterestPct: 100,
    }, extras: extras);

LandLead _lead(String terms, {String extent = '4 acre', String gps = ''}) =>
    LandLead(
      leadId: '1',
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: gps,
      village: 'Ikkadu',
      taluk: '',
      district: '',
      pincode: '',
      surveyNumber: '',
      landExtent: extent,
      ownerName: '',
      contactDetails: '',
      landType: LandType.agricultural,
      roadWidth: '',
      accessDetails: terms,
      notes: '',
      addedOn: DateTime(2026, 11, 1),
      status: LeadStatus.prospectMeetingCompleted,
    );

void main() {
  group('matches the team\'s site sheets', () {
    test('Tirur 2.06 acres', () {
      final r = Profitability.compute(_sheet(
        acres: 2.06,
        fsi: 0.65,
        min: 1800,
        max: 2000,
        landCost: 46350000,
        freeMoney: 46350000,
        regPct: 9,
        approval: 3500000,
        development: 4000000,
        marketing: 220,
      ));
      expect(r.saleableSqft, closeTo(58326.84, 0.01));
      expect(r.interest, closeTo(15614274.288, 0.01));
      expect(r.investedWithInterest, closeTo(80673750.488, 0.01));
      expect(r.totalCost, closeTo(94881179.088, 0.01));
      expect(r.saleMin, closeTo(104988312, 0.01));
      expect(r.profitMin, closeTo(10107132.912, 0.01));
      // Column G: profit ÷ (investment + interest).
      expect(r.profitMin / r.investedWithInterest, closeTo(0.12528403416, 1e-9));
      expect(r.saleMax, closeTo(116653680, 0.01));
      expect(r.profitMax, closeTo(21772500.912, 0.01));
      expect(r.profitMax / r.investedWithInterest, closeTo(0.26988333603, 1e-9));
      // The app's test: profit ÷ upfront investment (₹6.51 Cr) ≥ 75%.
      expect(r.investedAmount, closeTo(65059476.2, 0.01));
      expect(r.returnMin, closeTo(10107132.912 / 65059476.2, 1e-12));
      expect(r.targetProfit, closeTo(65059476.2 * 0.75, 0.01));
      expect(r.verdict, ProfitVerdict.marginal);
    });

    test('Sogandi 12.4 acres (net land area typed, 2-year interest)', () {
      final r = Profitability.compute(_sheet(
        acres: 12.4,
        landSqft: 524898,
        fsi: 0.59,
        min: 1800,
        max: 2000,
        landCost: 275000000,
        freeMoney: 100000000,
        years: 2,
        advanceYears: 2,
        regPct: 2,
        approval: 2500000,
        development: 4000000,
        marketing: 300,
      ));
      expect(r.interest, closeTo(88572833.52, 0.01));
      expect(r.totalCost, closeTo(545329779.52, 0.01));
      expect(r.profitMin, closeTo(12111896.48, 0.01));
      expect(r.profitMin / r.investedWithInterest, closeTo(0.04434974569, 1e-9));
      expect(r.investedAmount, closeTo(184526736.5, 0.01));
      expect(r.profitMax, closeTo(74049860.48, 0.01));
    });

    test('Pidarithangal 1.26 acres (part free money, balance from sales)', () {
      final r = Profitability.compute(_sheet(
        acres: 1.26,
        fsi: 0.7,
        min: 3800,
        max: 4200,
        landCost: 92500000.74,
        freeMoney: 50000000,
        regPct: 2,
        approval: 2500000,
        development: 4000000,
        marketing: 220,
      ));
      expect(r.costs.last.label, 'Land cost (excluding free money)');
      expect(r.costs.last.amount, closeTo(42500000.74, 0.01));
      expect(r.totalCost, closeTo(126229326.109752, 0.01));
      expect(r.profitMin, closeTo(19766369.890248, 0.01));
      expect(r.profitMin / r.investedWithInterest, closeTo(0.26731164489, 1e-9));
      expect(r.investedAmount, closeTo(59633095.6148, 0.01));
      // 33% of the upfront investment: short of 75%.
      expect(r.verdict, ProfitVerdict.marginal);
    });
  });

  test('extra cost lines are added, with interest when marked', () {
    final base = _sheet(
      acres: 2,
      fsi: 0.6,
      min: 3000,
      max: 3500,
      landCost: 60000000,
      freeMoney: 60000000,
      regPct: 9,
      approval: 2500000,
      development: 4000000,
      marketing: 220,
    );
    final before = Profitability.compute(base);
    final after = Profitability.compute(ProfitInputs(
      values: base.values,
      extras: const [
        ExtraCost(id: 'a', label: 'Compound wall', value: 1000000),
        ExtraCost(
            id: 'b',
            label: 'EB line',
            basis: ExtraCostBasis.perAcre,
            value: 500000,
            interestPct: 50),
      ],
    ));
    // 10 L + 2 acres × 5 L, plus 24% for a year on half the EB line.
    expect(after.totalCost - before.totalCost, closeTo(2000000 + 120000, 0.01));
    // Half the EB line is upfront investment; the wall (0%) isn't.
    expect(after.investedAmount - before.investedAmount, closeTo(500000, 0.01));
    expect(after.investment.map((x) => x.$1), contains('On EB line @ 50%'));
    expect(after.costs.map((c) => c.label), contains('Compound wall'));
  });

  test('the upfront shares of the standard costs can be changed', () {
    final base = _sheet(
      acres: 2,
      fsi: 0.6,
      min: 3000,
      max: 3500,
      landCost: 60000000,
      freeMoney: 60000000,
      regPct: 9,
      approval: 2500000,
      development: 4000000,
      marketing: 220,
    );
    final before = Profitability.compute(base);
    // Development paid fully up front instead of half.
    final after = Profitability.compute(
        base.withValues({ProfitField.developmentInterestPct: 100}));
    expect(after.investedAmount - before.investedAmount, closeTo(4000000, 0.01));
    expect(after.interest - before.interest, closeTo(4000000 * 0.24, 0.01));
  });

  test('verdict: profit of 75% of the upfront investment at the low price', () {
    ProfitInputs at(double price) => _sheet(
          acres: 2,
          fsi: 0.6,
          min: price,
          max: price + 500,
          landCost: 60000000,
          freeMoney: 60000000,
          regPct: 9,
          approval: 2500000,
          development: 4000000,
          marketing: 220,
        );
    ProfitVerdict v(double price) => Profitability.compute(at(price)).verdict;
    final p75 = Profitability.minPriceFor(at(3000))!;
    expect(v(0), ProfitVerdict.needsPrice);
    expect(v(1500), ProfitVerdict.notViable);
    expect(v(p75 - 300), ProfitVerdict.marginal);
    expect(v(p75 + 10), ProfitVerdict.viable);
    final r = Profitability.compute(at(p75 + 10));
    expect(r.profitMin, greaterThanOrEqualTo(r.investedAmount * 0.75));
  });

  test('suggests the highest land rate and the price that give 75%', () {
    final i = _sheet(
      acres: 2.06,
      fsi: 0.65,
      min: 1800,
      max: 2000,
      landCost: 46350000,
      freeMoney: 46350000,
      regPct: 9,
      approval: 3500000,
      development: 4000000,
      marketing: 220,
    );
    final rate = Profitability.maxLandRateFor(i)!;
    expect(rate, lessThan(22500000));
    final at = Profitability.compute(i.withValues({
      ProfitField.landRatePerAcre: rate,
      ProfitField.freeMoney: rate * 2.06,
    }));
    expect(at.returnMin, closeTo(0.75, 0.001));

    final price = Profitability.minPriceFor(i)!;
    expect(price, greaterThan(1800));
    expect(
        Profitability.compute(i.withValues({ProfitField.minPrice: price}))
            .returnMin,
        closeTo(0.75, 0.001));

    final text = Profitability.suggestion(Profitability.compute(i),
        term: 'Outright Purchase');
    expect(text, startsWith('Marginal: at ₹1,800/sq ft the profit is ₹1.01 Cr'));
    expect(text, contains('16% of the ₹6.51 Cr put in up front'));
    expect(text, contains('/acre'));
  });

  group('automatic figures from the lead', () {
    test('Outright Purchase: rate per acre, full land cost as free money', () {
      final i = Profitability.autoInputs(
          _lead('Outright Purchase\nRate per Acre: ₹3.50 Cr'),
          competitors: const []);
      expect(i[ProfitField.acres], 4);
      expect(i[ProfitField.landSqft], 4 * 43560);
      expect(i[ProfitField.landRatePerAcre], 35000000);
      expect(i[ProfitField.freeMoney], 140000000);
      expect(i[ProfitField.registrationPct], 9);
      expect(i[ProfitField.minPrice], 0);
      expect(i.edited, isEmpty);
    });

    test('Joint Venture: owner-first ratio gives the builder share', () {
      final i = Profitability.autoInputs(
          _lead('Joint Venture\nAdvance Amount: ₹1 Cr\n'
              'Advance Type: Refundable\nSharing Ratio: (owner)65:35( develop)'),
          competitors: const []);
      expect(i[ProfitField.builderSharePct], closeTo(35, 1e-9));
      expect(i[ProfitField.landRatePerAcre], 0);
      expect(i[ProfitField.refundableAdvance], 10000000);
      expect(i[ProfitField.freeMoney], 0);
    });

    test('Marketing: saleable area and owner rate per sq ft', () {
      final i = Profitability.autoInputs(
          _lead('Marketing\nTotal Saleable Area: 104544\n'
              'Rate per Sq. Ft.: ₹2,000\nAdvance Amount: ₹50,00,000'),
          competitors: const []);
      expect(i[ProfitField.plottablePct], closeTo(60, 1e-9));
      // ₹2,000 on 60% of each acre's 43,560 sq ft.
      expect(i[ProfitField.landRatePerAcre], closeTo(2000 * 43560 * 0.6, 1e-6));
      expect(i[ProfitField.refundableAdvance], 5000000);
    });

    test('the team\'s figures win and are marked as edited', () {
      final i = Profitability.autoInputs(
          _lead('Outright Purchase\nRate per Acre: ₹3.50 Cr'),
          competitors: const [],
          overrides: {
            ProfitField.minPrice: 2500,
            ProfitField.acres: 4.1,
          });
      expect(i[ProfitField.minPrice], 2500);
      expect(i[ProfitField.maxPrice], 2500); // never below the minimum
      expect(i[ProfitField.landSqft], closeTo(4.1 * 43560, 1e-6));
      expect(i.edited, {ProfitField.minPrice, ProfitField.acres});
    });
  });

  test('extra costs survive a save', () {
    const e = ExtraCost(
        id: 'x',
        label: 'Compound wall',
        basis: ExtraCostBasis.perAcre,
        value: 300000,
        interestPct: 50);
    final back = ExtraCost.fromJson(e.toJson());
    expect(back.label, 'Compound wall');
    expect(back.basis, ExtraCostBasis.perAcre);
    expect(back.value, 300000);
    expect(back.interestPct, 50);
    // Older saves: a yes/no "interest" meant all of it.
    expect(
        ExtraCost.fromJson({'id': 'o', 'label': 'Old', 'interest': true})
            .interestPct,
        100);
  });
}
