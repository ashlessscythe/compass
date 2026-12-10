import 'package:compass/features/quick_add/presentation/quick_add_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/compass_test_harness.dart';

void main() {
  setUp(setUpCompassWidgetTest);

  Future<void> quickAdd(WidgetTester tester, String text) async {
    await tester.tap(find.byKey(const Key('quick_add_button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(quickAddFieldKey), text);
    await tester.pumpAndSettle();
  }

  testWidgets('a sentence builds the missing path, then an item opens', (
    tester,
  ) async {
    final database = await pumpCompassAtDomainHome(tester);

    await quickAdd(tester, 'make a blue box in the shelf in my kitchen');
    final preview = find.byKey(const Key('quick_add_preview'));
    expect(
      find.descendant(of: preview, matching: find.text('New place')),
      findsNWidgets(2),
    );
    expect(
      find.descendant(of: preview, matching: find.text('New container')),
      findsOneWidget,
    );
    expect(find.text('Create 3 new'), findsOneWidget);

    await tester.tap(find.byKey(quickAddSubmitKey));
    await tester.pumpAndSettle();
    expect(find.byKey(quickAddSheetKey), findsNothing);
    expect(find.text('Kitchen'), findsOneWidget);

    // Now the same names are found instead of created.
    await quickAdd(tester, 'add my graduation ring to the blue box');
    expect(
      find.descendant(
        of: find.byKey(const Key('quick_add_preview')),
        matching: find.text('Found'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(quickAddSubmitKey));
    await tester.pumpAndSettle();

    // The item opens on its own page for details.
    expect(find.text('Graduation ring'), findsWidgets);
    expect(find.byKey(quickAddSheetKey), findsNothing);

    await disposeCompassApp(tester, database);
  });

  testWidgets('a list adds several items and stays put', (tester) async {
    final database = await pumpCompassAtDomainHome(tester);

    await quickAdd(
      tester,
      'add a bracelet a ring and a pendant to the box in the bedroom',
    );
    expect(find.text('Create 5 new'), findsOneWidget);
    for (final name in ['Bracelet', 'Ring', 'Pendant']) {
      expect(
        find.descendant(
          of: find.byKey(const Key('quick_add_preview')),
          matching: find.text(name),
        ),
        findsOneWidget,
      );
    }
    await tester.tap(find.byKey(quickAddSubmitKey));
    await tester.pumpAndSettle();
    expect(find.byKey(quickAddSheetKey), findsNothing);
    expect(
      find.textContaining('Added Bracelet, Ring and Pendant to Box'),
      findsOneWidget,
    );

    await disposeCompassApp(tester, database);
  });

  testWidgets('tiles build the sentence', (tester) async {
    final database = await pumpCompassAtDomainHome(tester);

    await tester.tap(find.byKey(const Key('quick_add_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('make a…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('crate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('in…'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byKey(quickAddFieldKey));
    expect(field.controller!.text, 'make a crate in ');

    await tester.tap(find.byKey(const Key('quick_add_help')));
    await tester.pumpAndSettle();
    expect(find.textContaining('says where'), findsOneWidget);

    await disposeCompassApp(tester, database);
  });
}
