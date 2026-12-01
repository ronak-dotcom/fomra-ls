import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/screens/land_lead/add_lead_screen.dart';
import 'package:fomra_ls/services/broker_directory.dart';

void main() {
  setUp(() => BrokerDirectory.instance.debugSeed(const [
        BrokerEntry(
          phone: '9841309113',
          displayName: 'Sebastin',
          aliases: ['sebastin', 'sabestin'],
        ),
        BrokerEntry(phone: '9514813669', displayName: 'Mani'),
        BrokerEntry(phone: '9840012345', displayName: 'Mani K'),
        BrokerEntry(phone: '9444012345', displayName: 'Ravi'),
        BrokerEntry(phone: '9444054321', displayName: 'Ravi'),
      ]));

  Future<(TextEditingController, TextEditingController)> pump(
      WidgetTester t) async {
    final name = TextEditingController();
    final number = TextEditingController();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            BrokerSourceFields(nameCtrl: name, numberCtrl: number),
            const TextField(key: ValueKey('elsewhere')),
          ]),
        ),
      ),
    ));
    return (name, number);
  }

  testWidgets('a known number fills and locks the broker name', (t) async {
    final (name, _) = await pump(t);
    await t.enterText(
        find.byKey(const ValueKey('broker-number')), '9841309113');
    await t.pump();
    expect(name.text, 'Sebastin');
    expect(find.textContaining('Known broker · Sebastin'), findsOneWidget);
    final field = t.widget<EditableText>(find.descendant(
        of: find.byKey(const ValueKey('broker-name')),
        matching: find.byType(EditableText)));
    expect(field.readOnly, isTrue);
  });

  testWidgets('typing a misspelt name suggests the known broker', (t) async {
    final (name, number) = await pump(t);
    await t.tap(find.byKey(const ValueKey('broker-name')));
    await t.enterText(find.byKey(const ValueKey('broker-name')), 'sabastin');
    await t.pump();
    final tile = find.byKey(const ValueKey('broker-suggestion-9841309113'));
    expect(tile, findsOneWidget);
    await t.tap(tile);
    await t.pump();
    expect(name.text, 'Sebastin');
    expect(number.text, '9841309113');
  });

  testWidgets('suggestions stay up after leaving the name box', (t) async {
    await pump(t);
    await t.tap(find.byKey(const ValueKey('broker-name')));
    await t.enterText(find.byKey(const ValueKey('broker-name')), 'man');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('broker-number')));
    await t.pump();
    // Still listed, so a tap can still fill the number.
    expect(find.byKey(const ValueKey('broker-suggestion-9514813669')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('broker-suggestion-9840012345')),
        findsOneWidget);
  });

  testWidgets('leaving the box with an exact known name fills the number',
      (t) async {
    final (name, number) = await pump(t);
    await t.tap(find.byKey(const ValueKey('broker-name')));
    await t.enterText(find.byKey(const ValueKey('broker-name')), 'mani');
    await t.pump();
    // Still typing: nothing filled yet ("Mani" could become "Mani K").
    expect(number.text, isEmpty);
    await t.tap(find.byKey(const ValueKey('elsewhere')));
    await t.pump();
    expect(number.text, '9514813669');
    expect(name.text, 'Mani');
    expect(find.textContaining('Known broker · Mani'), findsOneWidget);
  });

  testWidgets('two brokers with the same name still need a tap', (t) async {
    final (_, number) = await pump(t);
    await t.tap(find.byKey(const ValueKey('broker-name')));
    await t.enterText(find.byKey(const ValueKey('broker-name')), 'Ravi');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('elsewhere')));
    await t.pump();
    expect(number.text, isEmpty);
    expect(find.byKey(const ValueKey('broker-suggestion-9444012345')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('broker-suggestion-9444054321')),
        findsOneWidget);
  });

  testWidgets('a number already typed is never replaced', (t) async {
    final (_, number) = await pump(t);
    await t.enterText(
        find.byKey(const ValueKey('broker-number')), '9000011111');
    await t.tap(find.byKey(const ValueKey('broker-name')));
    await t.enterText(find.byKey(const ValueKey('broker-name')), 'Mani');
    await t.tap(find.byKey(const ValueKey('elsewhere')));
    await t.pump();
    expect(number.text, '9000011111');
  });
}
