import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/widgets/terms_deal_selector.dart';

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
}
