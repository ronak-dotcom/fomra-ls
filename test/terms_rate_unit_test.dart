import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/utils/lead_rate.dart';
import 'package:fomra_ls/widgets/lead_key_facts.dart';
import 'package:fomra_ls/widgets/terms_deal_selector.dart';

LandLead _lead(String terms, {String extent = '4 acre'}) => LandLead(
      leadId: '1',
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '',
      village: '',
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
  final outright = dealConfigByTitle('Outright Purchase')!;

  test('the rate follows the unit: per acre, or per sq ft for Sq. Ft.', () {
    List<String> ids(bool sqft, [Map<String, String> v = const {}]) => [
          for (final f in dealFieldsFor(outright, perSqft: sqft, values: v))
            f.id,
        ];
    expect(ids(false), ['rate_per_acre']);
    expect(ids(true), ['rate_per_sqft']);
    // An older lead's per-acre rate stays visible (and saved) until cleared.
    expect(ids(true, {'rate_per_acre': '₹7.50 Cr'}),
        ['rate_per_acre', 'rate_per_sqft']);
  });

  test('saved as "Rate per Sq. Ft." and read back', () {
    final raw = serializeTermsDeal(
      primaryTitle: 'Outright Purchase',
      perSqft: true,
      fieldValuesByDeal: {
        'outright_purchase': {'rate_per_sqft': '₹3,500', 'rate_per_acre': ''},
      },
    );
    expect(raw, 'Outright Purchase\nRate per Sq. Ft.: ₹3,500');
    final parsed = parseTermsDeal(raw);
    expect(parsed.fields['outright_purchase']!['rate_per_sqft'], '₹3,500');
  });

  test('rupee amounts get Indian grouping', () {
    const f = RupeeAmountFormatter();
    String fmt(String s) => f
        .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: s))
        .text;
    expect(fmt('3500'), '₹3,500');
    expect(fmt('450000'), '₹4,50,000');
    expect(fmt('abc'), '');
  });

  testWidgets('Sq. Ft. shows only Rate per Sq. Ft.; switching the unit '
      'updates the saved terms', (t) async {
    String? saved = 'Outright Purchase';
    var sqft = true;
    late StateSetter rebuild;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(builder: (context, setState) {
            rebuild = setState;
            return TermsDealSelector(
              value: saved,
              perSqft: sqft,
              onChanged: (v) => setState(() => saved = v),
            );
          }),
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Rate per Sq. Ft.'), findsOneWidget);
    expect(find.text('Rate per Acre'), findsNothing);

    await t.enterText(find.byKey(const ValueKey('rate-per-sqft')), '3500');
    await t.pump();
    expect(saved, 'Outright Purchase\nRate per Sq. Ft.: ₹3,500');

    // Back to acres: the per-acre rate is asked; the typed sq-ft rate is
    // still shown (it has a value) and kept.
    rebuild(() => sqft = false);
    await t.pumpAndSettle();
    expect(find.text('Rate per Acre'), findsOneWidget);
  });

  test('Marketing asks the plot rate per sq ft, whatever the land unit', () {
    final marketing = dealConfigByTitle('Marketing')!;
    List<String> ids(bool sqft) => [
          for (final f in dealFieldsFor(marketing, perSqft: sqft)) f.id,
        ];
    const all = [
      'number_of_plots',
      'total_saleable_area',
      'plot_rate_per_sqft',
      'advance_amount',
      'time_period',
    ];
    expect(ids(false), all);
    expect(ids(true), all);

    final raw = serializeTermsDeal(
      primaryTitle: 'Marketing',
      fieldValuesByDeal: {
        'marketing': {'number_of_plots': '24', 'plot_rate_per_sqft': '₹2,000'},
      },
    );
    expect(raw, 'Marketing\nNumber of Plots: 24\nRate per Sq. Ft.: ₹2,000');
    expect(parseTermsDeal(raw).fields['marketing']!['plot_rate_per_sqft'],
        '₹2,000');
  });

  test('the Marketing plot rate is shown, never counted as land value', () {
    final lead = _lead('Marketing\nNumber of Plots: 24\nRate per Sq. Ft.: ₹2,000');
    final r = LeadRate.of(lead);
    expect(r.plotRatePerSqft, 2000);
    expect(r.perAcre, isNull);
    expect(r.total, isNull);

    final facts = LeadKeyFacts.factsOf(lead);
    expect(facts.first.label, 'Rate / sq ft');
    expect(facts.first.value, '₹2,000');
    expect(facts.first.note, '24 plots');
    expect(leadRateLine(lead), 'Plots at ₹2,000/sq ft');

    final none = LeadKeyFacts.factsOf(_lead('Marketing\nNumber of Plots: 24'));
    expect(none.first.value, 'Not given');
    expect(leadRateLine(_lead('Marketing')), '');
  });

  testWidgets('Marketing shows the Rate per Sq. Ft. box and saves it',
      (t) async {
    String? saved = 'Marketing';
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(builder: (context, setState) {
            return TermsDealSelector(
              value: saved,
              onChanged: (v) => setState(() => saved = v),
            );
          }),
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Rate per Sq. Ft.'), findsOneWidget);
    await t.enterText(
        find.byKey(const ValueKey('plot-rate-per-sqft')), '2000');
    await t.pump();
    expect(saved, 'Marketing\nRate per Sq. Ft.: ₹2,000');
  });
}
