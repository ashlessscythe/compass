import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/core/errors/failures.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/assets/application/asset_service.dart';
import 'package:compass/features/catalog/presentation/catalog_match_actions.dart';
import 'package:compass/features/containers/application/container_service.dart';
import 'package:compass/features/domains/application/domain_pack_registry.dart';
import 'package:compass/features/domains/application/module_scope.dart';
import 'package:compass/features/locations/application/location_service.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/quick_add/presentation/quick_add_sheet.dart';
import 'package:compass/routing/routes.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/widgets/asset_card_tile.dart';
import 'package:compass/widgets/compass_scaffold.dart';
import 'package:compass/widgets/confirm_delete.dart';
import 'package:compass/widgets/empty_state.dart';
import 'package:compass/widgets/graph_tile.dart';
import 'package:compass/widgets/move_target_picker.dart';
import 'package:compass/widgets/name_prompt.dart';
import 'package:compass/widgets/path_breadcrumbs.dart';
import 'package:compass/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class LocationDetailPage extends ConsumerWidget {
  const LocationDetailPage({required this.locationId, super.key});

  final String locationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locations = ref.watch(locationsListProvider).valueOrNull ?? const [];
    final containers =
        ref.watch(containersListProvider).valueOrNull ?? const [];
    Location? location;
    for (final item in locations) {
      if (item.id == locationId) {
        location = item;
        break;
      }
    }

    if (location == null) {
      return const CompassScaffold(
        title: 'Place',
        body: Center(child: Text('This place is no longer here.')),
      );
    }

    final childPlaces = locations
        .where((item) => item.parentLocationId == locationId)
        .toList(growable: false);
    final rootContainers = containers
        .where(
          (item) =>
              item.locationId == locationId && item.parentContainerId == null,
        )
        .toList(growable: false);
    final activeModuleId = ref.watch(activeModuleIdProvider);
    final pack = activeModuleId == null
        ? null
        : ref
              .watch(domainPackRegistryProvider)
              .valueOrNull
              ?.packForModule(activeModuleId);
    // Items set down in the place itself, not in a container.
    final looseAssets = filterAssetsForModule(
      (ref.watch(assetsListProvider).valueOrNull ?? const []).where(
        (item) => item.locationId == locationId && item.containerId == null,
      ),
      pack,
      activeModuleId: activeModuleId,
    );

    return CompassScaffold(
      title: location.name,
      floatingActionButton: QuickAddButton(
        scope: QuickAddScope(locationId: locationId),
      ),
      actions: [
        IconButton(
          tooltip: 'Rename',
          onPressed: () => _rename(context, ref, location!),
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: 'Move',
          onPressed: () => _move(context, ref, location!, locations),
          icon: const Icon(Icons.drive_file_move_outline),
        ),
        IconButton(
          tooltip: 'Delete',
          onPressed: () => _delete(
            context,
            ref,
            name: location!.name,
            hasChildren: childPlaces.isNotEmpty || rootContainers.isNotEmpty,
          ),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
      body: ListView(
        children: [
          PathBreadcrumbs(
            crumbs: locationPathCrumbs(
              context,
              location,
              {for (final item in locations) item.id: item},
              currentLocationId: locationId,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (childPlaces.isEmpty &&
              rootContainers.isEmpty &&
              looseAssets.isEmpty)
            EmptyState(
              icon: Icons.add_location_alt_outlined,
              title: 'An empty place',
              body:
                  'Add a nested place or a container so things '
                  'have somewhere to live.',
              primaryLabel: 'Add place',
              onPrimary: () => _addPlace(context, ref),
              secondaryLabel: 'Add container',
              onSecondary: () => _addContainer(context, ref),
            )
          else ...[
            GraphChildSection(
              title: 'Places',
              tiles: [
                for (final item in childPlaces)
                  GraphTile(
                    title: item.name,
                    subtitle: item.path,
                    onTap: () => context.push(AppRoutes.locationPath(item.id)),
                  ),
              ],
              addLabel: 'Add place',
              onAdd: () => _addPlace(context, ref),
            ),
            const SizedBox(height: AppSpacing.md),
            GraphChildSection(
              title: 'Containers',
              tiles: [
                for (final item in rootContainers)
                  GraphTile(
                    title: item.name,
                    icon: Icons.inventory_2_outlined,
                    onTap: () => context.push(AppRoutes.containerPath(item.id)),
                  ),
              ],
              addLabel: 'Add container',
              onAdd: () => _addContainer(context, ref),
            ),
            if (looseAssets.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              SectionHeader(
                'Items',
                count: looseAssets.length,
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              ),
              for (final item in looseAssets)
                AssetCardTile(
                  asset: item,
                  onTap: () => context.push(AppRoutes.assetPath(item.id)),
                  onMatch: () => runSingleCardMatch(context, ref, item),
                ),
            ],
          ],
          // Room for the quick add button.
          const SizedBox(height: AppSpacing.xxxl + AppSpacing.md),
        ],
      ),
    );
  }

  Future<void> _addPlace(BuildContext context, WidgetRef ref) async {
    final name = await promptForName(
      context,
      title: 'New place',
      confirmLabel: 'Add',
    );
    if (name == null) {
      return;
    }
    final result = await ref
        .read(locationServiceProvider)
        .createLocation(
          name: name,
          parentLocationId: locationId,
        );
    if (context.mounted && result.isFailure) {
      showFailureSnackBar(context, result.failureOrNull!.message);
    }
  }

  Future<void> _addContainer(BuildContext context, WidgetRef ref) async {
    final name = await promptForName(
      context,
      title: 'New container',
      confirmLabel: 'Add',
    );
    if (name == null) {
      return;
    }
    final result = await ref
        .read(containerServiceProvider)
        .createContainer(
          name: name,
          locationId: locationId,
        );
    if (context.mounted && result.isFailure) {
      showFailureSnackBar(context, result.failureOrNull!.message);
    }
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    Location location,
  ) async {
    final name = await promptForName(
      context,
      title: 'Rename place',
      initial: location.name,
    );
    if (name == null) {
      return;
    }
    final result = await ref
        .read(locationServiceProvider)
        .renameLocation(
          id: location.id,
          name: name,
        );
    if (context.mounted && result.isFailure) {
      showFailureSnackBar(context, result.failureOrNull!.message);
    }
  }

  Future<void> _move(
    BuildContext context,
    WidgetRef ref,
    Location location,
    List<Location> locations,
  ) async {
    final byId = {for (final item in locations) item.id: item};
    final destinations = <MoveDestination>[
      if (location.parentLocationId != null)
        const MoveDestination(
          key: 'root',
          label: 'Top level',
          subtitle: 'No parent place',
          icon: Icons.home_outlined,
        ),
      for (final item in locations)
        if (item.id != location.id &&
            !_isUnderPlace(byId, ancestorId: location.id, candidateId: item.id))
          MoveDestination(
            key: 'location:${item.id}',
            label: item.name,
            subtitle: item.path ?? item.name,
          ),
    ];

    final picked = await pickMoveDestination(
      context,
      title: 'Move ${location.name}',
      destinations: destinations,
    );
    if (picked == null || !context.mounted) {
      return;
    }

    final parentLocationId = picked.key == 'root'
        ? null
        : picked.key.substring('location:'.length);
    final result = await ref
        .read(locationServiceProvider)
        .moveLocation(
          id: location.id,
          parentLocationId: parentLocationId,
        );
    if (context.mounted && result.isFailure) {
      showFailureSnackBar(context, result.failureOrNull!.message);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref, {
    required String name,
    required bool hasChildren,
  }) async {
    final body = hasChildren
        ? 'Delete “$name”? Nested places and containers under it '
              'will also be deleted. Assets will lose their place.'
        : 'Delete “$name”? This cannot be undone.';
    final confirmed = await confirmDelete(
      context,
      title: 'Delete place?',
      body: body,
    );
    if (!confirmed || !context.mounted) {
      return;
    }
    final result = await ref
        .read(locationServiceProvider)
        .deleteLocation(locationId);
    if (!context.mounted) {
      return;
    }
    if (result.isFailure) {
      showFailureSnackBar(context, result.failureOrNull!.message);
      return;
    }
    context.pop();
  }
}

bool _isUnderPlace(
  Map<String, Location> byId, {
  required String ancestorId,
  required String candidateId,
}) {
  var current = byId[candidateId];
  while (current?.parentLocationId != null) {
    if (current!.parentLocationId == ancestorId) {
      return true;
    }
    current = byId[current.parentLocationId];
  }
  return false;
}
