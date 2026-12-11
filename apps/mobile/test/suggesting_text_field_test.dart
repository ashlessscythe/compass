import 'package:compass/features/domains/presentation/pack_attribute_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('offers pack options while typing and keeps free text', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SuggestingTextField(
            controller: controller,
            label: 'Brand',
            suggestions: const ['DeWalt', 'Milwaukee', 'Makita', 'Dremel'],
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'ma');
    await tester.pumpAndSettle();
    expect(find.text('Makita'), findsOneWidget);
    expect(find.text('DeWalt'), findsNothing);

    await tester.tap(find.text('Makita'));
    await tester.pumpAndSettle();
    expect(controller.text, 'Makita');

    await tester.enterText(find.byType(TextFormField), 'Uncle Joe');
    await tester.pumpAndSettle();
    expect(controller.text, 'Uncle Joe');
    expect(find.byType(ListTile), findsNothing);
  });
}
