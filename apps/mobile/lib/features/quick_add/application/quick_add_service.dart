import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/metadata.dart';
import 'package:compass/core/errors/failures.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/assets/application/asset_service.dart';
import 'package:compass/features/containers/application/container_service.dart';
import 'package:compass/features/domains/application/module_scope.dart';
import 'package:compass/features/locations/application/location_service.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What a quick add made, so the sheet can open or announce it.
class QuickAddOutcome {
  const QuickAddOutcome({
    required this.kind,
    required this.id,
    required this.name,
    required this.created,
    this.names = const [],
    this.whereLabel,
    this.whereKind,
    this.whereId,
    this.assets = const [],
  });

  final QuickAddKind kind;
  final String id;
  final String name;

  /// How many places and containers were made along the way, plus the
  /// thing itself (0 when it already existed).
  final int created;

  /// The name of the place or container it went into.
  final String? whereLabel;

  /// Every new thing's name, for a list ("a bracelet, a ring…").
  final List<String> names;

  /// The place or container it went into.
  final QuickAddNodeKind? whereKind;
  final String? whereId;

  /// The new items, when items were made.
  final List<Asset> assets;

  bool get isList => names.length > 1;
}

class QuickAddService {
  QuickAddService({
    required LocationService locations,
    required ContainerService containers,
    required AssetService assets,
  }) : _locations = locations,
       _containers = containers,
       _assets = assets;

  final LocationService _locations;
  final ContainerService _containers;
  final AssetService _assets;

  /// Creates the missing parents in [plan], then the thing itself.
  Future<Result<QuickAddOutcome>> run(
    QuickAddPlan plan, {
    String? moduleId,
    String? assetTypeId,
  }) async {
    if (plan.problem != null) {
      return Result.failure(Failure.validation(message: plan.problem!));
    }
    if (plan.needsChoice) {
      return const Result.failure(
        Failure.validation(message: 'Pick which one you meant first'),
      );
    }

    final command = plan.command;
    final existing = plan.existingSubject;
    if (existing != null) {
      return Result.success(
        QuickAddOutcome(
          kind: existing.kind == QuickAddNodeKind.place
              ? QuickAddKind.place
              : QuickAddKind.container,
          id: existing.id,
          name: existing.name,
          created: 0,
        ),
      );
    }

    var created = 0;
    var parentKind = plan.anchor?.kind;
    var parentId = plan.anchor?.id;
    var parentName = plan.anchor?.name;

    for (final step in plan.steps) {
      if (step.status == QuickAddStepStatus.existing) {
        parentKind = step.node!.kind;
        parentId = step.node!.id;
        parentName = step.node!.name;
        continue;
      }
      if (step.kind == QuickAddNodeKind.place) {
        final result = await _locations.createLocation(
          name: step.name,
          parentLocationId: parentKind == QuickAddNodeKind.place
              ? parentId
              : null,
        );
        final place = result.valueOrNull;
        if (place == null) {
          return Result.failure(result.failureOrNull!);
        }
        parentKind = QuickAddNodeKind.place;
        parentId = place.id;
      } else {
        final result = await _containers.createContainer(
          name: step.name,
          locationId: parentKind == QuickAddNodeKind.place ? parentId : null,
          parentContainerId: parentKind == QuickAddNodeKind.container
              ? parentId
              : null,
        );
        final container = result.valueOrNull;
        if (container == null) {
          return Result.failure(result.failureOrNull!);
        }
        parentKind = QuickAddNodeKind.container;
        parentId = container.id;
      }
      parentName = step.name;
      created++;
    }

    final ids = <String>[];
    final names = <String>[];
    final assets = <Asset>[];
    for (final entry in command.entries) {
      final String id;
      final String name;
      switch (command.kind) {
        case QuickAddKind.place:
          final result = await _locations.createLocation(
            name: entry.name,
            parentLocationId: parentId,
          );
          final place = result.valueOrNull;
          if (place == null) {
            return Result.failure(result.failureOrNull!);
          }
          (id, name) = (place.id, place.name);
        case QuickAddKind.container:
          final result = await _containers.createContainer(
            name: entry.name,
            locationId: parentKind == QuickAddNodeKind.place ? parentId : null,
            parentContainerId: parentKind == QuickAddNodeKind.container
                ? parentId
                : null,
          );
          final container = result.valueOrNull;
          if (container == null) {
            return Result.failure(result.failureOrNull!);
          }
          (id, name) = (container.id, container.name);
        case QuickAddKind.item:
          final result = await _assets.createAsset(
            name: entry.name,
            quantity: entry.quantity,
            containerId: parentKind == QuickAddNodeKind.container
                ? parentId
                : null,
            locationId: parentKind == QuickAddNodeKind.place ? parentId : null,
            assetTypeId: assetTypeId,
            metadata: moduleId == null
                ? Metadata.empty
                : Metadata(values: {kCompassModuleIdMetadataKey: moduleId}),
          );
          final asset = result.valueOrNull;
          if (asset == null) {
            return Result.failure(result.failureOrNull!);
          }
          assets.add(asset);
          (id, name) = (asset.id, asset.name);
      }
      ids.add(id);
      names.add(name);
    }

    return Result.success(
      QuickAddOutcome(
        kind: command.kind,
        id: ids.first,
        name: names.first,
        names: names,
        created: created + ids.length,
        whereLabel: parentName,
        whereKind: parentKind,
        whereId: parentId,
        assets: assets,
      ),
    );
  }
}

final quickAddServiceProvider = Provider<QuickAddService>((ref) {
  return QuickAddService(
    locations: ref.watch(locationServiceProvider),
    containers: ref.watch(containerServiceProvider),
    assets: ref.watch(assetServiceProvider),
  );
});
