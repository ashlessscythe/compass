import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/metadata.dart';
import 'package:compass/features/domains/application/pack_csv_adapter.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/domains/infrastructure/domain_pack_loader.dart';
import 'package:flutter_test/flutter_test.dart';

/// Content checks for the bundled packs: every reference resolves, and
/// imported spreadsheet text maps onto the pack's dropdown options.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DomainPack mtg;
  late DomainPack jewelry;
  final packs = <String, DomainPack>{};

  setUpAll(() async {
    for (final id in DomainPackLoader.bundledPackAssets.keys) {
      packs[id] = await DomainPackLoader().loadBundled(id);
    }
    mtg = packs['mtg']!;
    jewelry = packs['jewelry']!;
  });

  for (final packId in DomainPackLoader.bundledPackAssets.keys) {
    test('$packId manifest references are consistent', () {
      final pack = packs[packId]!;
      final typeIds = pack.assetTypes.map((t) => t.id).toSet();
      final attrKeys = pack.attributeDefinitions.map((d) => d.key).toSet();
      final vocabularies =
          pack.controlledValues.map((v) => v.vocabularyKey).toSet();

      expect(typeIds, contains(pack.defaultAssetTypeId));
      for (final type in pack.assetTypes) {
        if (type.parentId != null) {
          expect(typeIds, contains(type.parentId), reason: type.id);
        }
      }
      for (final def in pack.attributeDefinitions) {
        if (def.valueType == 'enum') {
          expect(vocabularies, contains(def.vocabularyKey), reason: def.key);
        }
        if (def.suggestionsKey != null) {
          expect(vocabularies, contains(def.suggestionsKey), reason: def.key);
          expect(def.valueType, isNot('enum'), reason: def.key);
        }
      }
      for (final field in pack.csvImport.fields) {
        if (field.attributeKey != null) {
          expect(attrKeys, contains(field.attributeKey), reason: field.key);
        }
      }
      for (final column in pack.csvExport.columns) {
        if (column.attributeKey != null) {
          expect(attrKeys, contains(column.attributeKey), reason: column.header);
        }
      }

      final aliases = <String>{};
      for (final field in pack.csvImport.fields) {
        for (final alias in field.headerAliases) {
          expect(aliases.add(alias), isTrue, reason: 'duplicate alias $alias');
        }
      }
      final ids = [
        ...pack.attributeDefinitions.map((d) => d.id),
        ...pack.controlledValues.map((v) => v.id),
      ];
      expect(ids.toSet().length, ids.length);
    });
  }

  for (final packId in ['clothing', 'electronics', 'tools']) {
    test('$packId categories cover every subtype', () {
      final pack = packs[packId]!;
      final adapter = PackCsvAdapter(pack);
      final mapped = <String>{};
      for (final value in pack.controlledValues
          .where((v) => v.vocabularyKey == '$packId.category')) {
        final typeId = adapter.assetTypeIdForCategoryCanonical(
          value.canonicalKey,
        );
        expect(typeId, isNotNull, reason: value.canonicalKey);
        mapped.add(typeId!);
      }
      for (final type in pack.assetTypes) {
        if (type.id != pack.defaultAssetTypeId) {
          expect(mapped, contains(type.id), reason: type.id);
        }
      }
      expect(pack.voice.itemNoun, isNot('thing'));
      for (final key in [
        ...?pack.voice.editKeys,
        ...?pack.voice.describeKeys,
      ]) {
        if (key == 'notes') continue;
        expect(pack.definitionForKey(key), isNotNull, reason: key);
      }
    });
  }

  test('new packs map spreadsheet text onto their options', () {
    final clothing = packs['clothing']!;
    final tools = packs['tools']!;
    final electronics = packs['electronics']!;
    expect(
      PackCsvAdapter(clothing).assetTypeIdForCategory('T-Shirt'),
      't_shirt',
    );
    expect(
      clothing.controlledValueFor('clothing.material', 'merino')?.label,
      'Merino',
    );
    expect(
      tools.controlledValueFor('tools.condition', 'like new')?.canonicalKey,
      'tools.condition.like_new',
    );
    expect(
      electronics.controlledValueFor('electronics.status', 'Lent Out')?.label,
      'Lent Out',
    );
    final result = PackCsvAdapter(tools).createParser().parse(
      'Tool Name,Brand,Battery Platform,Serial #,Lent To\n'
      'Hammer drill,DeWalt,DeWalt 20V MAX,SN123,Sam\n',
    );
    expect(result.dialectId, 'spreadsheet');
    final row = result.rows.first;
    expect(row.field('brand'), 'DeWalt');
    expect(row.field('batteryPlatform'), 'DeWalt 20V MAX');
    expect(row.field('serialNumber'), 'SN123');
    expect(row.field('lentTo'), 'Sam');
  });

  test('jewelry categories map to asset types', () {
    final adapter = PackCsvAdapter(jewelry);
    for (final value in jewelry.controlledValues
        .where((v) => v.vocabularyKey == 'jewelry.category')) {
      expect(
        adapter.assetTypeIdForCategoryCanonical(value.canonicalKey),
        isNotNull,
        reason: value.canonicalKey,
      );
    }
    expect(adapter.assetTypeIdForCategory('Brooch'), 'brooch');
    expect(adapter.assetTypeIdForCategory('cufflinks'), 'cufflinks');
  });

  test('controlledValueFor matches canonical keys, labels and short codes', () {
    expect(
      mtg.controlledValueFor('mtg.finish', 'mtg.finish.foil')?.label,
      'Foil',
    );
    expect(mtg.controlledValueFor('mtg.finish', 'foil')?.label, 'Foil');
    expect(mtg.controlledValueFor('mtg.finish', 'etched')?.label, 'Etched');
    expect(mtg.controlledValueFor('mtg.condition', 'NM')?.label, 'Near Mint');
    expect(
      mtg.controlledValueFor('mtg.condition', 'lightly played')?.canonicalKey,
      'mtg.condition.lp',
    );
    expect(
      jewelry.controlledValueFor('jewelry.condition', 'Excellent')?.canonicalKey,
      'jewelry.condition.excellent',
    );
    expect(
      jewelry.controlledValueFor('jewelry.condition', 'needs repair')?.label,
      'Needs Repair',
    );
    expect(
      jewelry.controlledValueFor('jewelry.material', '14k gold')?.canonicalKey,
      'jewelry.material.gold.14k',
    );
    expect(jewelry.controlledValueFor('jewelry.material', 'Gold'), isNull);
    expect(jewelry.controlledValueFor('jewelry.material', ''), isNull);
    expect(jewelry.controlledValueFor(null, 'Gold'), isNull);
  });

  test('labelForAttributeValue shows labels for imported enum text', () {
    final adapter = PackCsvAdapter(mtg);
    expect(adapter.labelForAttributeValue('condition', 'nm'), 'Near Mint');
    expect(adapter.labelForAttributeValue('finish', 'foil'), 'Foil');
    expect(adapter.labelForAttributeValue('condition', 'SP'), 'SP');
    expect(adapter.labelForAttributeValue('set', 'm10'), 'm10');
  });

  test('pack export writes enum labels, not canonical keys', () {
    final exporter = PackCsvAdapter(mtg).createExporter();
    final asset = Asset(
      id: 'a1',
      name: 'Opt',
      assetTypeId: 'mtg_card',
      createdAt: DateTime.utc(2024),
      updatedAt: DateTime.utc(2024),
      metadata: Metadata(
        values: {
          'set': 'xln',
          'condition': 'mtg.condition.nm',
          'finish': 'foil',
          'language': 'Japanese',
        },
      ),
    );
    final row = exporter.rowForAsset(asset, 'Home / Box / Opt');
    expect(row.attributes['condition'], 'Near Mint');
    expect(row.attributes['finish'], 'Foil');
    expect(row.attributes['set'], 'xln');
    expect(row.attributes['language'], 'Japanese');
  });

  test('Moxfield export columns import language, price and flags', () {
    final parser = PackCsvAdapter(mtg).createParser();
    const content = 'Count,Tradelist Count,Name,Edition,Condition,Language,'
        'Foil,Tags,Last Modified,Collector Number,Alter,Proxy,Purchase Price\n'
        '1,0,Opt,xln,NM,Japanese,etched,,2024-01-01,65,False,False,0.25\n';
    final result = parser.parse(content);
    expect(result.dialectId, 'moxfield');
    final row = result.rows.first;
    expect(row.field('language'), 'Japanese');
    expect(row.field('purchasePrice'), '0.25');
    expect(row.field('altered'), 'False');
    expect(row.field('proxy'), 'False');
    expect(row.finish, 'etched');
  });

  test('jewelry insurance columns import', () {
    final parser = PackCsvAdapter(jewelry).createParser();
    const content = 'Item Name,Jewelry Type,Amount,Serial Number,'
        'GIA Report,Appraisal Date,Date Acquired\n'
        'Watch,Watch,1200,A1234,GIA 123,2024-05-01,2019-12-25\n';
    final row = parser.parse(content).rows.first;
    expect(row.quantity, 1);
    expect(row.field('serialNumber'), 'A1234');
    expect(row.field('certificateNumber'), 'GIA 123');
    expect(row.field('appraisalDate'), '2024-05-01');
    expect(row.field('acquiredDate'), '2019-12-25');
  });
}
