import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:compass/app.dart';
import 'package:compass/bootstrap.dart';
import 'package:compass/core/domain/entities/metadata.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/assets/application/asset_service.dart';
import 'package:compass/features/containers/application/container_service.dart';
import 'package:compass/features/locations/application/location_service.dart';
import 'package:compass/routing/app_router.dart';
import 'package:compass/routing/routes.dart';
import 'package:compass/shared/providers/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/compass_test_harness.dart';

/// App Store screenshots.
///
/// Seeds a realistic sample inventory, walks the main screens and prints a
/// `<<<STILL:name>>>` marker on each one. `tool/capture_store_screenshots.sh`
/// watches for the markers and takes a `simctl` screenshot of the simulator,
/// which keeps the real iOS status bar and safe areas.
///
/// For a quick preview on a desktop target, pass
/// `--dart-define=STORE_SHOTS_DIR=/abs/path` and each still is also rendered
/// from the Flutter layer tree into that folder (no status bar).
///
/// Not part of `flutter test`; run it through the script.
const _previewDir = String.fromEnvironment('STORE_SHOTS_DIR');

/// Preview canvas in physical pixels, e.g. `1320x2868` (iPhone 6.9")
/// or `2064x2752` (iPad 13").
const _previewSize = String.fromEnvironment(
  'STORE_SHOTS_SIZE',
  defaultValue: '1320x2868',
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('store screenshots', (tester) async {
    await _loadFonts();
    final container = await bootstrap();
    addTearDown(container.dispose);
    final database = container.read(appDatabaseProvider);
    await database.delete(database.assets).go();
    await database.delete(database.containers).go();
    await database.delete(database.locations).go();


    if (_previewDir.isNotEmpty) {
      final parts = _previewSize.split('x').map(double.parse).toList();
      final ratio = parts[0] > 1600 ? 2.0 : 3.0;
      tester.view.physicalSize = Size(parts[0], parts[1]);
      tester.view.devicePixelRatio = ratio;
      // Roughly the iOS status bar / home indicator insets.
      tester.view.padding = FakeViewPadding(
        top: (ratio == 3 ? 62 : 24) * ratio,
        bottom: (ratio == 3 ? 34 : 20) * ratio,
      );
      addTearDown(tester.view.reset);
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const CompassApp(),
      ),
    );
    await settlePastSplash(tester);
    // Seed once the domain packs (and their asset types) are installed.
    final ids = await _seed(container);
    await tester.pumpAndSettle();
    final router = container.read(appRouterProvider);

    await openDomainHome(
      tester,
      displayName: CompassTestDomains.jewelryDisplayName,
    );

    // Search shows the full path to every match.
    await _search(tester, 'ring');
    await _still(tester, '01-search');

    // An item: where it lives plus its details.
    await _push(tester, router, AppRoutes.assetPath(ids.ring));
    await _still(tester, '02-item');
    router.pop();
    await tester.pumpAndSettle();

    // A container with an NFC tag and its contents.
    await _push(tester, router, AppRoutes.containerPath(ids.jewelryBox));
    await _still(tester, '03-container');
    router.pop();
    await tester.pumpAndSettle();

    // The dashboard with places.
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    await _still(tester, '04-home');

    // Cards: search a Magic collection by name.
    await tester.tap(find.byTooltip('All domains'));
    await tester.pumpAndSettle();
    await openDomainHome(tester);
    await _search(tester, 'bolt');
    await _still(tester, '05-cards');

    // Every collection in one app.
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('All domains'));
    await tester.pumpAndSettle();
    await _still(tester, '06-domains');
  });
}

/// Fetches the app's Google Fonts before the first frame, retrying network
/// errors, so a dropped download can't fail the run or leave a still in the
/// fallback font. Once loaded, the app's own theme reuses them.
Future<void> _loadFonts() async {
  for (var attempt = 1; ; attempt++) {
    // A guarded zone also catches the loads that google_fonts leaves unawaited.
    final done = Completer<Object?>();
    // The outcome arrives through `done`, not the zone's return value.
    // ignore: unawaited_futures
    runZonedGuarded(
      () async {
        GoogleFonts.interTextTheme();
        GoogleFonts.spaceGroteskTextTheme();
        await GoogleFonts.pendingFonts();
        if (!done.isCompleted) {
          done.complete(null);
        }
      },
      (error, _) {
        if (!done.isCompleted) {
          done.complete(error);
        }
      },
    );
    final failure = await done.future;
    if (failure == null) {
      return;
    }
    if (attempt == 5) {
      throw StateError('Could not load fonts: $failure');
    }
    // Shows in the capture log.
    // ignore: avoid_print
    print('Font download failed (attempt $attempt), retrying: $failure');
    await Future<void>.delayed(Duration(seconds: 2 * attempt));
  }
}

typedef _Ids = ({String ring, String jewelryBox});

/// Sample inventory: a home and a storage unit, jewelry and Magic cards.
Future<_Ids> _seed(ProviderContainer container) async {
  final places = container.read(locationServiceProvider);
  final boxes = container.read(containerServiceProvider);
  final items = container.read(assetServiceProvider);

  Future<String> place(String name, [String? parent]) async =>
      (await places.createLocation(name: name, parentLocationId: parent))
          .unwrap
          .id;
  Future<String> box(String name, {String? place, String? inside}) async =>
      (await boxes.createContainer(
        name: name,
        locationId: place,
        parentContainerId: inside,
      ))
          .unwrap
          .id;
  Future<String> item(
    String name,
    String containerId,
    String type, [
    Map<String, dynamic> values = const {},
    int quantity = 1,
  ]) async =>
      (await items.createAsset(
        name: name,
        containerId: containerId,
        assetTypeId: type,
        quantity: quantity,
        metadata: Metadata(values: values),
      ))
          .unwrap
          .id;

  final home = await place('Home');
  final bedroom = await place('Bedroom', home);
  final office = await place('Office', home);
  await place('Garage', home);
  final storage = await place('Storage unit');
  await place('Cabin');

  final dresser = await box('Dresser', place: bedroom);
  final jewelryBox = await box('Jewelry box', inside: dresser);
  await boxes.pairNfcTag(id: jewelryBox, nfcTagId: '04A1B2C3D45E80');
  final safe = await box('Fire safe', place: bedroom);
  final shelf = await box('Card shelf', place: office);
  final binder = await box('Trade binder', inside: shelf);
  final deckBox = await box('Commander deck box', inside: shelf);
  final bulk = await box('Bulk box 3', place: storage);

  final ring = await item(
    "Grandma's engagement ring",
    jewelryBox,
    'engagement_ring',
    {
      'category': 'jewelry.category.engagement_ring',
      'material': 'jewelry.material.platinum',
      'purity': '950',
      'gemstone': 'Diamond',
      'carat': 1.2,
      'cut': 'Old European',
      'color': 'H',
      'clarity': 'VS1',
      'style': 'Solitaire',
      'era': 'Art Deco',
      'hallmark': 'PT950',
      'size': '6',
      'appraisalValue': 6800,
      'appraisalDate': '2025-03-14',
      'condition': 'jewelry.condition.excellent',
    },
  );
  await item('Gold signet ring', jewelryBox, 'ring', {
    'category': 'jewelry.category.ring',
    'material': 'jewelry.material.gold.14k',
    'size': '9',
  });
  await item('Pearl necklace', jewelryBox, 'necklace', {
    'category': 'jewelry.category.necklace',
    'gemstone': 'Akoya pearl',
  });
  await item('Gold hoop earrings', jewelryBox, 'earring', {
    'category': 'jewelry.category.earring',
    'material': 'jewelry.material.gold.18k',
  });
  await item('Sapphire tennis bracelet', jewelryBox, 'bracelet', {
    'category': 'jewelry.category.bracelet',
    'material': 'jewelry.material.gold.white',
    'gemstone': 'Sapphire',
  });
  await item('Wedding band', safe, 'ring', {
    'category': 'jewelry.category.ring',
    'material': 'jewelry.material.gold.rose',
  });
  await item('Automatic dive watch', safe, 'watch', {
    'category': 'jewelry.category.watch',
    'material': 'jewelry.material.stainless_steel',
  });
  await item('Silver ring set', bulk, 'ring', {
    'category': 'jewelry.category.ring',
    'material': 'jewelry.material.silver.sterling',
  });

  await item('Lightning Bolt', binder, 'mtg_card', {
    'set': 'm11',
    'collectorNumber': '149',
  });
  for (final (name, where, quantity) in [
    ('Lightning Bolt', deckBox, 1),
    ('Lightning Bolt', bulk, 4),
    ('Boltwave', bulk, 2),
    ('Thunderbolt', bulk, 1),
    ('Counterspell', binder, 2),
    ('Sol Ring', deckBox, 1),
  ]) {
    await item(name, where, 'mtg_card', const {}, quantity);
  }

  return (ring: ring, jewelryBox: jewelryBox);
}

Future<void> _search(WidgetTester tester, String query) async {
  await tester.enterText(find.byKey(const Key('home_search_field')), query);
  await tester.pumpAndSettle();
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

Future<void> _push(WidgetTester tester, GoRouter router, String path) async {
  // Not awaited: push completes when the route pops.
  // ignore: unawaited_futures
  router.push(path);
  await tester.pumpAndSettle();
}

Future<void> _still(WidgetTester tester, String name) async {
  await tester.pumpAndSettle();
  if (_previewDir.isNotEmpty) {
    await _renderPreview(tester, name);
  }
  // Host script watches stdout and runs `simctl io … screenshot`.
  // ignore: avoid_print
  print('<<<STILL:$name>>>');
  await Future<void>.delayed(const Duration(milliseconds: 2200));
}

Future<void> _renderPreview(WidgetTester tester, String name) async {
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  // The root layer already scales by the device pixel ratio.
  final image = await tester.runAsync(
    () => layer.toImage(Offset.zero & tester.view.physicalSize),
  );
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  await File('$_previewDir/$name.png')
      .writeAsBytes(bytes!.buffer.asUint8List());
}

extension<T> on Result<T> {
  T get unwrap =>
      valueOrNull ?? (throw StateError('Seed failed: $failureOrNull'));
}
