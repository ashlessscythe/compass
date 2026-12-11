import 'package:compass/database/app_database.dart';
import 'package:compass/features/domains/infrastructure/domain_pack_loader.dart';
import 'package:compass/features/domains/infrastructure/domain_pack_manifest_repository.dart';
import 'package:compass/features/domains/infrastructure/domain_pack_seeder.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '.',
    );
  });

  group('domain pack', () {
    test('bundled MTG v1.json parses', () async {
      final pack = await DomainPackLoader().loadBundled('mtg');
      expect(pack.id, 'mtg');
      expect(pack.moduleId, 'mtg');
      expect(pack.defaultAssetTypeId, 'mtg_card');
      expect(pack.providers.catalog?.id, 'scryfall');
      expect(
        pack.csvImport.fields.any((f) => f.key == 'name' && f.required == true),
        isTrue,
      );
    });

    test('bundled jewelry v1.json parses', () async {
      final pack = await DomainPackLoader().loadBundled('jewelry');
      expect(pack.id, 'jewelry');
      expect(pack.moduleId, 'jewelry');
      expect(pack.defaultAssetTypeId, 'jewelry');
      expect(pack.tagline, 'Know where every piece is.');
      expect(pack.providers.catalog, isNull);
      expect(pack.assetTypes.length, greaterThanOrEqualTo(6));
    });

    test('pack CSV import maps scryfall field to attribute key', () async {
      final pack = await DomainPackLoader().loadBundled('mtg');
      expect(
        pack.attributeKeyForCsvField('scryfallId'),
        'scryfall.card_id',
      );
    });

    test('seeder installs every bundled pack with types and attribute definitions',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final loader = DomainPackLoader();
      final seeder = DomainPackSeeder(db);
      for (final packId in DomainPackLoader.bundledPackAssets.keys) {
        await seeder.seedIfNeeded(await loader.loadBundled(packId));
      }

      final installed = await db.select(db.installedDomainPacks).get();
      expect(
        installed.map((row) => row.packId).toSet(),
        DomainPackLoader.bundledPackAssets.keys.toSet(),
      );

      final types = await db.select(db.assetTypes).get();
      expect(types.any((t) => t.id == 'mtg_card'), isTrue);
      expect(types.any((t) => t.id == 'ring'), isTrue);
      expect(types.any((t) => t.id == 'engagement_ring'), isTrue);

      expect(types.any((t) => t.id == 'sneakers'), isTrue);
      expect(types.any((t) => t.id == 'laptop'), isTrue);
      expect(types.any((t) => t.id == 'impact_driver'), isTrue);

      final defs = await db.select(db.packAttributeDefinitions).get();
      expect(defs.length, greaterThanOrEqualTo(20));
    });

    test('row ids never collide across bundled packs', () async {
      // Asset types, attribute definitions and options share tables across
      // packs, so an id reused by a second pack would be silently dropped.
      final seen = <String>{};
      for (final packId in DomainPackLoader.bundledPackAssets.keys) {
        final pack = await DomainPackLoader().loadBundled(packId);
        for (final id in [
          ...pack.assetTypes.map((t) => 'type:${t.id}'),
          ...pack.attributeDefinitions.map((d) => 'attr:${d.id}'),
          ...pack.controlledValues.map((v) => 'value:${v.id}'),
        ]) {
          expect(seen.add(id), isTrue, reason: '$packId reuses $id');
        }
      }
    });

    test('seeder still installs types after manifest backfill', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final loader = DomainPackLoader();
      final repo = DomainPackManifestRepository(db);
      final seeder = DomainPackSeeder(db);
      final pack = await loader.loadBundled('mtg');
      final raw = await loader.loadBundledRaw('mtg');

      // Same order as DomainPackRegistry.initialize: backfill row, then seed.
      await repo.backfillBundledIfMissing(
        pack: pack,
        sourceUrl: loader.sourceUrlForPackId('mtg'),
        manifestJson: raw,
      );
      await seeder.seedIfNeeded(pack);

      final types = await db.select(db.assetTypes).get();
      expect(types.any((t) => t.id == 'mtg_card'), isTrue);
      final defs = await db.select(db.packAttributeDefinitions).get();
      expect(defs, isNotEmpty);
    });
  });
}
