import 'package:compass/core/constants/app_constants.dart';
import 'package:compass/core/errors/failures.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/assets/application/asset_service.dart';
import 'package:compass/features/containers/application/container_service.dart';
import 'package:compass/features/export/application/export_service.dart';
import 'package:compass/features/locations/application/location_service.dart';
import 'package:compass/features/nfc/application/nfc_service.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/quick_add/presentation/quick_add_sheet.dart';
import 'package:compass/features/search/application/search_service.dart';
import 'package:compass/routing/routes.dart';
import 'package:compass/core/domain/entities/container.dart' as graph;
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/theme/app_typography.dart';
import 'package:compass/widgets/compass_mark.dart';
import 'package:compass/widgets/empty_state.dart';
import 'package:compass/widgets/graph_tile.dart';
import 'package:compass/widgets/name_prompt.dart';
import 'package:compass/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class HomePage extends HookConsumerWidget {
  const HomePage({
    super.key,
    this.title,
    this.subtitle,
    this.moduleId,
    this.onBackToDomains,
    this.onOpenDomainSettings,
  });

  final String? title;
  final String? subtitle;
  final String? moduleId;
  final VoidCallback? onBackToDomains;
  final VoidCallback? onOpenDomainSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final query = useState('');
    final assets = ref.watch(assetsListProvider);
    final containers = ref.watch(containersListProvider);
    final locations = ref.watch(locationsListProvider);
    final hits = query.value.trim().isEmpty
        ? const AsyncValue<List<SearchHit>>.data([])
        : ref.watch(
            moduleSearchHitsProvider((
              moduleId: moduleId,
              query: query.value,
            )),
          );

    final moduleCount = moduleId != null
        ? ref.watch(moduleAssetCountProvider(moduleId!))
        : null;
    final assetCount = moduleCount ?? (assets.valueOrNull?.length ?? 0);
    final containerCount = containers.valueOrNull?.length ?? 0;
    final locationCount = locations.valueOrNull?.length ?? 0;
    final rootPlaces = (locations.valueOrNull ?? const [])
        .where((item) => item.parentLocationId == null)
        .toList(growable: false);

    return Scaffold(
      floatingActionButton: const QuickAddButton(scope: QuickAddScope.home()),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              theme.scaffoldBackgroundColor,
              theme.colorScheme.surface.withValues(alpha: 0.35),
              theme.scaffoldBackgroundColor,
            ],
          ),
        ),
        child: SafeArea(
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: AppSpacing.pagePadding,
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (onBackToDomains != null)
                            IconButton(
                              tooltip: 'All domains',
                              onPressed: onBackToDomains,
                              icon: const Icon(Icons.apps_outlined),
                            )
                          else
                            const CompassMark(size: 36),
                          const Spacer(),
                          if (onOpenDomainSettings != null)
                            IconButton(
                              tooltip: 'Domain settings',
                              onPressed: onOpenDomainSettings,
                              icon: const Icon(Icons.tune_outlined),
                            ),
                          IconButton(
                            tooltip: 'Scan NFC',
                            onPressed: () => _scanNfc(context, ref),
                            icon: const Icon(Icons.nfc_outlined),
                          ),
                          IconButton(
                            tooltip: 'Settings',
                            onPressed: () => context.push(AppRoutes.settings),
                            icon: const Icon(Icons.settings_outlined),
                          ),
                          IconButton(
                            tooltip: 'About',
                            onPressed: () => context.push(AppRoutes.about),
                            icon: const Icon(Icons.info_outline),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Text(
                        title ?? AppConstants.appName,
                        style: theme.textTheme.displaySmall,
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        subtitle ?? AppConstants.tagline,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      _HomeSearchField(
                        onChanged: (value) => query.value = value,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      if (query.value.trim().isNotEmpty)
                        _SearchResults(
                          hits: hits,
                          query: query.value.trim(),
                          moduleId: moduleId,
                        )
                      else if (rootPlaces.isEmpty)
                        EmptyState(
                          icon: Icons.add_location_alt_outlined,
                          title: 'Map your first place',
                          body:
                              'Add a place to start mapping '
                              'where things live.',
                          primaryLabel: 'Add place',
                          onPrimary: () => _addPlace(context, ref),
                        )
                      else ...[
                        Text(
                          'Dashboard',
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _MetricsCard(
                          metrics: [
                            (label: 'Assets', value: assetCount),
                            (label: 'Containers', value: containerCount),
                            (label: 'Places', value: locationCount),
                          ],
                        ),
                        SectionHeader('Places', count: rootPlaces.length),
                        ...rootPlaces.map(
                          (item) => GraphTile(
                            title: item.name,
                            subtitle: _placeSummary(
                              item.id,
                              locations.valueOrNull ?? const [],
                              containers.valueOrNull ?? const [],
                            ),
                            onTap: () => context.push(
                              AppRoutes.locationPath(item.id),
                            ),
                          ),
                        ),
                        AddRow(
                          label: 'Add place',
                          onTap: () => _addPlace(context, ref),
                        ),
                        if (moduleId != null) ...[
                          const SizedBox(height: AppSpacing.lg),
                          _Footnote(
                            'Places and containers are shared across domains; '
                            'only items tagged to ${title ?? 'this domain'} '
                            'appear in search and export.',
                          ),
                        ],
                        // Room for the quick add button.
                        const SizedBox(height: AppSpacing.xxxl + AppSpacing.lg),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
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
        );
    if (context.mounted && result.isFailure) {
      showFailureSnackBar(context, result.failureOrNull!.message);
    }
  }

  Future<void> _scanNfc(BuildContext context, WidgetRef ref) async {
    final result = await ref.read(nfcServiceProvider).openContainerFromScan();
    if (!context.mounted) {
      return;
    }
    if (result.isFailure) {
      final failure = result.failureOrNull!;
      if (failure.message == 'NFC scan cancelled') {
        return;
      }
      showFailureSnackBar(context, failure.message);
      return;
    }
    await context.push(AppRoutes.containerPath(result.valueOrNull!.id));
  }
}

/// "2 places · 3 containers" under a root place, or null when it is empty.
String? _placeSummary(
  String placeId,
  List<Location> locations,
  List<graph.Container> containers,
) {
  final places = locations.where((l) => l.parentLocationId == placeId).length;
  final boxes = containers
      .where((c) => c.locationId == placeId && c.parentContainerId == null)
      .length;
  final parts = [
    if (places > 0) '$places ${places == 1 ? 'place' : 'places'}',
    if (boxes > 0) '$boxes ${boxes == 1 ? 'container' : 'containers'}',
  ];
  return parts.isEmpty ? 'Empty' : parts.join(' · ');
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({
    required this.hits,
    required this.query,
    this.moduleId,
  });

  final AsyncValue<List<SearchHit>> hits;
  final String query;
  final String? moduleId;

  @override
  Widget build(BuildContext context) {
    return hits.when(
      data: (items) {
        if (items.isEmpty) {
          final theme = Theme.of(context);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
            child: Center(
              child: Column(
                children: [
                  const IconWell(
                    icon: Icons.search_off_outlined,
                    size: 56,
                    iconSize: 26,
                    muted: true,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text('No matches.', style: theme.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    'Nothing named “$query” here yet.',
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              'Results',
              count: items.length,
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            ),
            ...items.map(
              (hit) => GraphTile(
                title: hit.name,
                subtitle: hit.path,
                icon: switch (hit.kind) {
                  SearchHitKind.location => Icons.place_outlined,
                  SearchHitKind.container => Icons.inventory_2_outlined,
                  SearchHitKind.asset => assetIconForModule(moduleId),
                },
                onTap: () {
                  switch (hit.kind) {
                    case SearchHitKind.location:
                      context.push(AppRoutes.locationPath(hit.id));
                    case SearchHitKind.container:
                      context.push(AppRoutes.containerPath(hit.id));
                    case SearchHitKind.asset:
                      context.push(AppRoutes.assetPath(hit.id));
                  }
                },
              ),
            ),
          ],
        );
      },
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
        child: Center(
          child: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      ),
      error: (error, _) => Text('Search failed: $error'),
    );
  }
}

class _HomeSearchField extends HookWidget {
  const _HomeSearchField({required this.onChanged});

  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController();
    final focusNode = useFocusNode();
    useListenable(controller);

    return TextField(
      key: const Key('home_search_field'),
      controller: controller,
      focusNode: focusNode,
      decoration: InputDecoration(
        hintText: 'Search by name',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: controller.text.isNotEmpty
            ? IconButton(
                tooltip: 'Clear',
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
                icon: const Icon(Icons.close),
              )
            : null,
      ),
      textInputAction: TextInputAction.done,
      onChanged: onChanged,
      onSubmitted: (_) => focusNode.unfocus(),
      onTapOutside: (_) => focusNode.unfocus(),
    );
  }
}

/// One card, three counts: big tabular numbers over quiet labels.
class _MetricsCard extends StatelessWidget {
  const _MetricsCard({required this.metrics});

  final List<({String label, int value})> metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outlineVariant),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primaryContainer,
            scheme.surfaceContainerLow.withValues(alpha: 0.85),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: IntrinsicHeight(
          child: Row(
            children: [
              for (var i = 0; i < metrics.length; i++) ...[
                if (i > 0)
                  VerticalDivider(
                    width: 1,
                    indent: AppSpacing.xxs,
                    endIndent: AppSpacing.xxs,
                    color: scheme.outlineVariant,
                  ),
                Expanded(
                  child: Semantics(
                    label: '${metrics[i].value} ${metrics[i].label}',
                    excludeSemantics: true,
                    child: Column(
                      children: [
                        Text(
                          '${metrics[i].value}',
                          style: theme.textTheme.headlineLarge?.copyWith(
                            fontFeatures: AppTypography.tabular,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          metrics[i].label.toUpperCase(),
                          style: theme.textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            Icons.info_outline,
            size: 16,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
      ],
    );
  }
}
