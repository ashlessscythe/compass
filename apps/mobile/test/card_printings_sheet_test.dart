import 'package:compass/features/catalog/application/catalog_providers.dart';
import 'package:compass/features/catalog/domain/card_metadata_provider.dart';
import 'package:compass/features/catalog/domain/card_printing.dart';
import 'package:compass/features/catalog/presentation/card_printings_sheet.dart';
import 'package:compass/widgets/card_zoom_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _FakeCatalog implements CardMetadataProvider {
  _FakeCatalog(this.prints);

  final List<CardPrinting> prints;

  @override
  Future<List<CardPrinting>> listPrints(
    String oracleId, {
    bool allowNetwork = true,
  }) async =>
      prints;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _fetched = DateTime.utc(2026);

final _current = CardPrinting(
  id: 'cur',
  oracleId: 'oracle-bolt',
  name: 'Lightning Bolt',
  setCode: 'm10',
  setName: 'Magic 2010',
  collectorNumber: '146',
  rarity: 'common',
  artist: 'Christopher Moeller',
  fetchedAt: _fetched,
);

final _alt = CardPrinting(
  id: 'alt',
  oracleId: 'oracle-bolt',
  name: 'Lightning Bolt',
  setCode: '2xm',
  setName: 'Double Masters',
  collectorNumber: '129',
  rarity: 'uncommon',
  artist: 'Christopher Moeller',
  fetchedAt: _fetched,
  details: const CardPrintingDetails(
    finishes: ['nonfoil', 'foil'],
    releasedAt: '2020-08-07',
    frame: '2015',
    borderColor: 'black',
    usd: '2.10',
    usdFoil: '4.50',
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('printingPreviewRows', () {
    test('lists set, number, rarity, finishes, frame and prices', () {
      final rows = {
        for (final row in printingPreviewRows(_alt)) row.label: row.value,
      };
      expect(rows['Set'], 'Double Masters (2XM)');
      expect(rows['Collector number'], '#129');
      expect(rows['Rarity'], 'Uncommon');
      expect(rows['Artist'], 'Christopher Moeller');
      expect(rows['Released'], '2020-08-07');
      expect(rows['Finishes'], 'Nonfoil, Foil');
      expect(rows['Frame'], '2015, black border');
      expect(rows['Scryfall prices'], 'USD 2.10 · foil 4.50');
      expect(rows.containsKey('Promo'), isFalse);
      expect(rows.containsKey('Language'), isFalse);
    });

    test('shows promo types, treatments and non-English language', () {
      final promo = CardPrinting(
        id: 'p',
        name: 'Lightning Bolt',
        setCode: 'plst',
        collectorNumber: '1',
        fetchedAt: _fetched,
        details: const CardPrintingDetails(
          promo: true,
          promoTypes: ['prerelease', 'stamped_set'],
          fullArt: true,
          frameEffects: ['extended_art'],
          lang: 'ja',
        ),
      );
      final rows = {
        for (final row in printingPreviewRows(promo)) row.label: row.value,
      };
      expect(rows['Set'], 'PLST');
      expect(rows['Promo'], 'prerelease, stamped set');
      expect(rows['Treatment'], 'full art, extended art');
      expect(rows['Language'], 'JA');
    });
  });

  group('CardPrintingsSheet', () {
    late List<CardPrinting> applied;
    String? applyError;

    setUp(() {
      applied = [];
      applyError = null;
    });

    Future<void> openSheet(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mtgCardCatalogProvider
                .overrideWithValue(_FakeCatalog([_current, _alt])),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => CardPrintingsSheet(
                      currentId: _current.id,
                      oracleId: 'oracle-bolt',
                      catalogEnabled: true,
                      imageLoader: (printing, size, face) async => null,
                      onApply: (printing) async {
                        applied.add(printing);
                        return applyError;
                      },
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('tapping a printing previews it without applying', (
      tester,
    ) async {
      await openSheet(tester);
      expect(find.text('Other printings'), findsOneWidget);
      expect(find.text('Double Masters'), findsOneWidget);

      await tester.tap(find.text('Double Masters'));
      await tester.pumpAndSettle();

      expect(applied, isEmpty);
      expect(find.text('Other printings'), findsNothing);
      expect(find.text('#129'), findsOneWidget);
      expect(find.text('Nonfoil, Foil'), findsOneWidget);
      expect(find.text('Use this printing'), findsOneWidget);
    });

    testWidgets('tapping the preview art opens the zoom viewer', (
      tester,
    ) async {
      await openSheet(tester);
      await tester.tap(find.text('Double Masters'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('printing-preview-art')));
      await tester.pumpAndSettle();
      expect(find.byType(CardZoomViewer), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(CardZoomViewer), findsNothing);
      expect(find.text('Use this printing'), findsOneWidget);
      expect(applied, isEmpty);
    });

    testWidgets('back returns to the list and applies nothing', (
      tester,
    ) async {
      await openSheet(tester);
      await tester.tap(find.text('Double Masters'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Back'));
      await tester.pumpAndSettle();

      expect(find.text('Other printings'), findsOneWidget);
      expect(applied, isEmpty);
    });

    testWidgets('dismissing the sheet from a preview applies nothing', (
      tester,
    ) async {
      await openSheet(tester);
      await tester.tap(find.text('Double Masters'));
      await tester.pumpAndSettle();

      // Tap the barrier above the sheet.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(find.text('Use this printing'), findsNothing);
      expect(find.text('Other printings'), findsNothing);
      expect(applied, isEmpty);
    });

    testWidgets('use this printing applies it and closes the sheet', (
      tester,
    ) async {
      await openSheet(tester);
      await tester.tap(find.text('Double Masters'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Use this printing'));
      await tester.pumpAndSettle();

      expect(applied.map((p) => p.id), ['alt']);
      expect(find.text('Use this printing'), findsNothing);
      expect(find.text('Other printings'), findsNothing);
    });

    testWidgets('a failed apply keeps the preview open and reports it', (
      tester,
    ) async {
      applyError = 'Could not save';
      await openSheet(tester);
      await tester.tap(find.text('Double Masters'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Use this printing'));
      await tester.pumpAndSettle();

      expect(applied.map((p) => p.id), ['alt']);
      expect(find.text('Use this printing'), findsOneWidget);
      expect(find.text('Could not save'), findsOneWidget);
    });

    testWidgets('the current printing cannot be re-applied', (tester) async {
      await openSheet(tester);
      await tester.tap(find.text('Magic 2010'));
      await tester.pumpAndSettle();

      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Current printing'),
      );
      expect(button.onPressed, isNull);
      expect(applied, isEmpty);
    });
  });
}
