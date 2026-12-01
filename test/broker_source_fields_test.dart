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
        BrokerEntry(phone: '9841355210', displayName: 'Selvam K'),
        BrokerEntry(phone: '9514813669', displayName: 'Mani'),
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
          child: BrokerSourceFields(nameCtrl: name, numberCtrl: number),
        ),
      ),
    ));
    return (name, number);
  }

  bool nameLocked(WidgetTester t) => t
      .widget<EditableText>(find.descendant(
          of: find.byKey(const ValueKey('broker-name')),
          matching: find.byType(EditableText)))
      .readOnly;

  final number = find.byKey(const ValueKey('broker-number'));

  testWidgets('a known number fills and locks the broker name', (t) async {
    final (name, _) = await pump(t);
    await t.enterText(number, '9841309113');
    await t.pump();
    expect(name.text, 'Sebastin');
    expect(find.textContaining('Known broker · Sebastin'), findsOneWidget);
    expect(nameLocked(t), isTrue);
  });

  testWidgets('no suggestions before 5 digits', (t) async {
    await pump(t);
    await t.enterText(number, '9841');
    await t.pump();
    expect(find.byKey(const ValueKey('broker-suggestion-9841309113')),
        findsNothing);
    expect(find.text('Known brokers show after 5 digits.'), findsOneWidget);
  });

  testWidgets('5 digits suggest brokers with that number; a tap fills both',
      (t) async {
    final (name, num) = await pump(t);
    await t.enterText(number, '98413');
    await t.pump();
    expect(find.byKey(const ValueKey('broker-suggestion-9841309113')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('broker-suggestion-9841355210')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('broker-suggestion-9514813669')),
        findsNothing);
    await t.tap(find.byKey(const ValueKey('broker-suggestion-9841355210')));
    await t.pump();
    expect(num.text, '9841355210');
    expect(name.text, 'Selvam K');
  });

  testWidgets('the name box waits for the number; a new number opens it',
      (t) async {
    final (name, _) = await pump(t);
    expect(nameLocked(t), isTrue);
    await t.enterText(number, '9000011111');
    await t.pump();
    expect(nameLocked(t), isFalse);
    expect(find.text("New number: type the broker's name."), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('broker-name')), 'Ravi');
    await t.pump();
    // A same-name broker is never picked from the name.
    expect(find.byKey(const ValueKey('broker-suggestion-9444012345')),
        findsNothing);
    expect(name.text, 'Ravi');
  });

  testWidgets('changing the number off a known broker clears their name',
      (t) async {
    final (name, _) = await pump(t);
    await t.enterText(number, '9514813669');
    await t.pump();
    expect(name.text, 'Mani');
    await t.enterText(number, '951481366');
    await t.pump();
    expect(name.text, isEmpty);
  });
}
