import 'dart:io';

import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/container.dart' as graph;
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/core/errors/failures.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/assets/application/asset_service.dart';
import 'package:compass/features/catalog/application/catalog_prefs.dart';
import 'package:compass/features/catalog/domain/card_printing.dart';
import 'package:compass/features/catalog/domain/mtg_metadata_keys.dart';
import 'package:compass/features/catalog/infrastructure/card_image_cache.dart';
import 'package:compass/features/catalog/presentation/card_details_sheet.dart';
import 'package:compass/features/catalog/presentation/card_printings_sheet.dart';
import 'package:compass/features/catalog/presentation/catalog_match_actions.dart';
import 'package:compass/features/domains/application/domain_asset_catalog.dart';
import 'package:compass/features/domains/application/domain_pack_registry.dart';
import 'package:compass/features/domains/application/module_scope.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/domains/presentation/pack_attribute_form.dart';
import 'package:compass/features/containers/application/container_service.dart';
import 'package:compass/features/locations/application/location_service.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/search/application/search_service.dart';
import 'package:compass/features/voice/presentation/voice_mode_page.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/theme/app_typography.dart';
import 'package:compass/widgets/card_zoom_viewer.dart';
import 'package:compass/widgets/compass_scaffold.dart';
import 'package:compass/widgets/confirm_delete.dart';
import 'package:compass/widgets/empty_state.dart';
import 'package:compass/widgets/flipping_card_art.dart';
import 'package:compass/widgets/graph_tile.dart';
import 'package:compass/widgets/mana_cost_row.dart';
import 'package:compass/widgets/move_target_picker.dart';
import 'package:compass/widgets/name_prompt.dart';
import 'package:compass/widgets/path_breadcrumbs.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The mic in an item's top bar: fills in its details by voice.
const assetVoiceEditKey = Key('asset_voice_edit');

class AssetDetailPage extends ConsumerWidget {
  const AssetDetailPage({required this.assetId, super.key});

  final String assetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locations = ref.watch(locationsListProvider).valueOrNull ?? const [];
    final containers =
        ref.watch(containersListProvider).valueOrNull ?? const [];
    final assets = ref.watch(assetsListProvider).valueOrNull ?? const [];
    final catalogEnabled = ref.watch(catalogEnabledProvider);

    Asset? asset;
    for (final item in assets) {
      if (item.id == assetId) {
        asset = item;
        break;
      }
    }

    if (asset == null) {
      return const CompassScaffold(
        title: 'Asset',
        body: Center(child: Text('This asset is no longer here.')),
      );
    }

    final currentAsset = asset;
    final catalogPack = ref.watch(assetCatalogPackProvider(currentAsset));
    final showCatalogUi = catalogPack != null;

    final locationById = {for (final loc in locations) loc.id: loc};
    final containerById = {for (final item in containers) item.id: item};
    final crumbs = assetPathCrumbs(
      context,
      currentAsset,
      locationById,
      containerById,
    );
    final scryfallId = MtgMetadataKeys.scryfallIdOf(
      currentAsset.metadata.values,
    );
    final setCode = MtgMetadataKeys.stringOf(
      currentAsset.metadata.values,
      MtgMetadataKeys.setCode,
    );
    final collector = MtgMetadataKeys.stringOf(
      currentAsset.metadata.values,
      MtgMetadataKeys.collectorNumber,
    );

    return CompassScaffold(
      title: currentAsset.name,
      actions: [
        IconButton(
          key: assetVoiceEditKey,
          tooltip: 'Edit details by voice',
          onPressed: () => openVoiceMode(
            context,
            scope: QuickAddScope(
              containerId: currentAsset.containerId,
              locationId: currentAsset.containerId == null
                  ? currentAsset.locationId
                  : null,
            ),
            editAssetId: currentAsset.id,
          ),
          icon: const Icon(Icons.mic_none),
        ),
        IconButton(
          tooltip: 'Rename',
          onPressed: () => _rename(context, ref, currentAsset),
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: 'Move',
          onPressed: () => _move(
            context,
            ref,
            currentAsset,
            containers,
            locationById,
            containerById,
          ),
          icon: const Icon(Icons.drive_file_move_outline),
        ),
        PopupMenuButton<_AssetMenuAction>(
          tooltip: 'More',
          onSelected: (action) async {
            switch (action) {
              case _AssetMenuAction.rematch:
                await runSingleCardMatch(
                  context,
                  ref,
                  currentAsset,
                  rematch: true,
                );
              case _AssetMenuAction.clearMatch:
                await runClearCardMatch(context, ref, currentAsset);
              case _AssetMenuAction.delete:
                await _delete(context, ref, name: currentAsset.name);
            }
          },
          itemBuilder: (context) => [
            if (showCatalogUi)
              PopupMenuItem(
                value: _AssetMenuAction.rematch,
                enabled: catalogEnabled,
                child: Text(
                  scryfallId == null ? 'Match with Scryfall' : 'Rematch',
                ),
              ),
            if (showCatalogUi && scryfallId != null)
              const PopupMenuItem(
                value: _AssetMenuAction.clearMatch,
                child: Text('Clear match'),
              ),
            if (showCatalogUi) const PopupMenuDivider(),
            const PopupMenuItem(
              value: _AssetMenuAction.delete,
              child: Text('Delete'),
            ),
          ],
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PathBreadcrumbs(crumbs: crumbs),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: showCatalogUi
                ? (scryfallId != null
                      ? _MatchedCardPanel(
                          asset: currentAsset,
                          pack: catalogPack,
                          scryfallId: scryfallId,
                          catalogEnabled: catalogEnabled,
                          onMatch: () =>
                              runSingleCardMatch(context, ref, currentAsset),
                        )
                      : _UnmatchedCardBody(
                          asset: currentAsset,
                          pack: catalogPack,
                          catalogEnabled: catalogEnabled,
                          onMatch: () =>
                              runSingleCardMatch(context, ref, currentAsset),
                          setCode: setCode,
                          collector: collector,
                        ))
                : _GenericAssetBody(asset: currentAsset),
          ),
        ],
      ),
    );
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    Asset asset,
  ) async {
    final name = await promptForName(
      context,
      title: 'Rename asset',
      initial: asset.name,
    );
    if (name == null) {
      return;
    }
    final result = await ref
        .read(assetServiceProvider)
        .renameAsset(
          id: asset.id,
          name: name,
        );
    if (context.mounted && result.isFailure) {
      showFailureSnackBar(context, result.failureOrNull!.message);
    }
  }

  Future<void> _move(
    BuildContext context,
    WidgetRef ref,
    Asset asset,
    List<graph.Container> containers,
    Map<String, Location> locationById,
    Map<String, graph.Container> containerById,
  ) async {
    final destinations = [
      for (final item in containers)
        if (item.id != asset.containerId)
          MoveDestination(
            key: item.id,
            label: item.name,
            subtitle: containerPath(item, locationById, containerById),
            icon: Icons.inventory_2_outlined,
          ),
    ];

    final picked = await pickMoveDestination(
      context,
      title: 'Move ${asset.name}',
      destinations: destinations,
    );
    if (picked == null || !context.mounted) {
      return;
    }

    final result = await ref
        .read(assetServiceProvider)
        .moveAsset(
          id: asset.id,
          containerId: picked.key,
        );
    if (context.mounted && result.isFailure) {
      showFailureSnackBar(context, result.failureOrNull!.message);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref, {
    required String name,
  }) async {
    final confirmed = await confirmDelete(
      context,
      title: 'Delete asset?',
      body: 'Delete “$name”? This cannot be undone.',
    );
    if (!confirmed || !context.mounted) {
      return;
    }
    final result = await ref.read(assetServiceProvider).deleteAsset(assetId);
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

enum _AssetMenuAction { rematch, clearMatch, delete }

class _GenericAssetBody extends ConsumerWidget {
  const _GenericAssetBody({required this.asset});

  final Asset asset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final registry = ref.watch(domainPackRegistryProvider).valueOrNull;
    final pack = registry == null
        ? null
        : owningPackForAsset(
            asset,
            registry.installedPacks,
            activeModuleId: ref.watch(activeModuleIdProvider),
          );

    String? typeName;
    if (pack != null) {
      for (final type in pack.assetTypes) {
        if (type.id == asset.assetTypeId) {
          typeName = type.name;
          break;
        }
      }
    }
    final hasNotes = asset.notes != null && asset.notes!.trim().isNotEmpty;

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.xl - 4),
              border: Border.all(color: theme.colorScheme.outlineVariant),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  theme.colorScheme.primaryContainer,
                  theme.colorScheme.surfaceContainerLow.withValues(alpha: 0.85),
                ],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md + 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconWell(
                        icon: assetIconForModule(pack?.moduleId),
                        size: 48,
                        iconSize: 24,
                      ),
                      const Spacer(),
                      _HeroPill(
                        label: 'Qty ${asset.quantity}',
                        icon: Icons.layers_outlined,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (typeName != null) ...[
                    Text(
                      typeName.toUpperCase(),
                      style: theme.textTheme.labelSmall,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                  ],
                  Text(asset.name, style: theme.textTheme.headlineLarge),
                  if (hasNotes) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(asset.notes!, style: theme.textTheme.bodyMedium),
                  ],
                ],
              ),
            ),
          ),
          if (pack != null) ...[
            const SizedBox(height: AppSpacing.lg),
            PackAttributeForm(asset: asset, pack: pack),
          ],
        ],
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurface,
                fontFeatures: AppTypography.tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnmatchedCardBody extends StatelessWidget {
  const _UnmatchedCardBody({
    required this.asset,
    required this.pack,
    required this.catalogEnabled,
    required this.onMatch,
    required this.setCode,
    required this.collector,
  });

  final Asset asset;
  final DomainPack pack;
  final bool catalogEnabled;
  final VoidCallback onMatch;
  final String? setCode;
  final String? collector;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StickyCardArt(
          child: _CardArtPlaceholder(
            catalogEnabled: catalogEnabled,
            onMatch: onMatch,
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            children: [
              if (setCode != null || collector != null)
                Text(
                  [
                    if (setCode != null) setCode!.toUpperCase(),
                    if (collector != null) '#$collector',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              _YourCopy(asset: asset, pack: pack),
            ],
          ),
        ),
      ],
    );
  }
}

class _CardArtPlaceholder extends StatelessWidget {
  const _CardArtPlaceholder({
    required this.catalogEnabled,
    required this.onMatch,
  });

  final bool catalogEnabled;
  final VoidCallback onMatch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomPaint(
      painter: DashedBorderPainter(
        color: theme.colorScheme.outline,
        radius: AppRadius.lg,
        strokeWidth: 1.5,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          color: theme.colorScheme.surfaceContainerLow.withValues(alpha: 0.6),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          // Scales down on short screens instead of overflowing the art box.
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 200,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const IconWell(
                      icon: Icons.style_outlined,
                      size: 56,
                      iconSize: 26,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'No catalog match',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      'Match it to show the card art and printing details.',
                      style: theme.textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton.tonal(
                      onPressed: catalogEnabled ? onMatch : null,
                      child: const Text('Match with Scryfall'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Caps card art height so sticky header leaves room for scroll content.
class _StickyCardArt extends StatelessWidget {
  const _StickyCardArt({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxArtHeight = MediaQuery.sizeOf(context).height * 0.45;
        final width = constraints.maxWidth;
        var artHeight = width * 7 / 5;
        var artWidth = width;
        if (artHeight > maxArtHeight) {
          artHeight = maxArtHeight;
          artWidth = artHeight * 5 / 7;
        }
        return Center(
          child: SizedBox(
            width: artWidth,
            height: artHeight,
            child: child,
          ),
        );
      },
    );
  }
}

class _MatchedCardPanel extends ConsumerStatefulWidget {
  const _MatchedCardPanel({
    required this.asset,
    required this.pack,
    required this.scryfallId,
    required this.catalogEnabled,
    required this.onMatch,
  });

  final Asset asset;
  final DomainPack pack;
  final String scryfallId;
  final bool catalogEnabled;
  final VoidCallback onMatch;

  @override
  ConsumerState<_MatchedCardPanel> createState() => _MatchedCardPanelState();
}

class _MatchedCardPanelState extends ConsumerState<_MatchedCardPanel> {
  var _faceIndex = 0;
  Future<({CardPrinting printing, List<File?> files})>? _bundle;

  @override
  void didUpdateWidget(covariant _MatchedCardPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scryfallId != widget.scryfallId ||
        oldWidget.asset.updatedAt != widget.asset.updatedAt) {
      _bundle = null;
      _faceIndex = 0;
    }
  }

  Future<({CardPrinting printing, List<File?> files})> _loadBundle() async {
    final printing = await loadCardPrinting(ref, widget.asset);
    if (printing == null) {
      throw StateError('missing printing');
    }
    final count = printing.isMultiFace ? printing.faces.length : 1;
    final files = <File?>[];
    for (var i = 0; i < count; i++) {
      files.add(
        await loadCardImage(
          ref,
          scryfallId: widget.scryfallId,
          size: CardImageSize.normal,
          faceIndex: i,
          urlOverride: printing.imageUrlForFace(i, normal: true),
        ),
      );
    }
    return (printing: printing, files: files);
  }

  void _flip(int faceCount) {
    if (faceCount < 2) {
      return;
    }
    setState(() => _faceIndex = (_faceIndex + 1) % faceCount);
  }

  @override
  Widget build(BuildContext context) {
    _bundle ??= _loadBundle();
    return FutureBuilder(
      future: _bundle,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _StickyCardArt(
                child: Center(
                  child: FilledButton.tonal(
                    onPressed: widget.catalogEnabled ? widget.onMatch : null,
                    child: const Text('Retry match'),
                  ),
                ),
              ),
              const Spacer(),
            ],
          );
        }
        final bundle = snapshot.data;
        if (bundle == null) {
          return const Column(
            children: [
              Expanded(child: Center(child: CircularProgressIndicator())),
            ],
          );
        }

        final printing = bundle.printing;
        final files = bundle.files;
        final faces = printing.faces;
        final multi = printing.isMultiFace;
        final safeIndex = multi ? _faceIndex.clamp(0, faces.length - 1) : 0;
        final face = printing.faceAt(safeIndex);
        final typeLine = face?.typeLine ?? printing.typeLine;
        final manaCost = face?.manaCost ?? printing.manaCost;
        final faceName = multi ? (face?.name ?? printing.name) : null;
        final oracleText = face?.oracleText ?? printing.oracleText;
        final combat = printing.combatStatsForFace(safeIndex);
        final theme = Theme.of(context);

        final artFaces = <Widget>[
          for (var i = 0; i < files.length; i++)
            if (files[i] != null)
              Image.file(
                files[i]!,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
              )
            else
              const Center(child: Icon(Icons.broken_image_outlined)),
        ];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _StickyCardArt(
              child: Semantics(
                button: true,
                label: 'Zoom card art',
                child: GestureDetector(
                  key: const ValueKey('card-art-zoom'),
                  onTap: () => showCardZoomViewer(
                    context,
                    title: printing.name,
                    initialFace: safeIndex,
                    faces: [
                      for (var i = 0; i < files.length; i++)
                        CardZoomFace(
                          preview: Future.value(
                            files[i] == null ? null : FileImage(files[i]!),
                          ),
                          hd: cardZoomImageFromFile(
                            loadCardImage(
                              ref,
                              scryfallId: widget.scryfallId,
                              size: CardImageSize.large,
                              faceIndex: i,
                              urlOverride: cardImageUrl(
                                printing,
                                i,
                                CardImageSize.large,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FlippingCardArt(
                        faceIndex: safeIndex,
                        faces: artFaces,
                      ),
                      const Positioned(
                        right: 10,
                        bottom: 10,
                        child: CardZoomHint(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (multi) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Text(
                    'Face ${safeIndex + 1} of ${faces.length}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  FilledButton.tonalIcon(
                    onPressed: () => _flip(faces.length),
                    icon: const Icon(Icons.flip),
                    label: Text(
                      printing.layout == 'split' ? 'Other half' : 'Flip',
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.sm,
              children: [
                TextButton(
                  onPressed: () => showCardDetailsSheet(
                    context,
                    printing: printing,
                    face: face,
                  ),
                  child: const Text('Details'),
                ),
                if (printing.oracleId != null && printing.oracleId!.isNotEmpty)
                  TextButton(
                    onPressed: () => showCardPrintingsSheet(
                      context,
                      ref,
                      asset: widget.asset,
                      current: printing,
                      catalogEnabled: widget.catalogEnabled,
                    ),
                    child: const Text('Other printings'),
                  ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 280),
                    child: Column(
                      key: ValueKey(safeIndex),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (faceName != null && faceName.isNotEmpty)
                          Text(faceName, style: theme.textTheme.titleMedium),
                        if (typeLine != null)
                          Text(typeLine, style: theme.textTheme.bodyLarge),
                        const SizedBox(height: AppSpacing.xs),
                        _ManaAndColorRow(
                          manaCost: manaCost,
                          cmc: printing.cmc,
                          colors: (face != null && face.colors.isNotEmpty)
                              ? face.colors
                              : printing.colors,
                          colorIdentity: printing.colorIdentity,
                        ),
                        if (oracleText != null && oracleText.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text(oracleText, style: theme.textTheme.bodyMedium),
                        ],
                        if (combat != null) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text(combat, style: theme.textTheme.titleMedium),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    [
                      if (printing.setName != null &&
                          printing.setName!.isNotEmpty)
                        printing.setName!
                      else
                        printing.setCode.toUpperCase(),
                      '#${printing.collectorNumber}',
                      if (printing.rarity != null &&
                          printing.rarity!.isNotEmpty)
                        titleCase(printing.rarity!),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (printing.artist != null && printing.artist!.isNotEmpty)
                    Text(
                      printing.artist!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  _YourCopy(asset: widget.asset, pack: widget.pack),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ManaAndColorRow extends StatelessWidget {
  const _ManaAndColorRow({
    required this.manaCost,
    required this.cmc,
    required this.colors,
    required this.colorIdentity,
  });

  final String? manaCost;
  final double? cmc;
  final List<String> colors;
  final List<String> colorIdentity;

  bool get _identityDiffers {
    if (colorIdentity.isEmpty) {
      return false;
    }
    if (colors.length != colorIdentity.length) {
      return true;
    }
    for (var i = 0; i < colors.length; i++) {
      if (colors[i] != colorIdentity[i]) {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final hasMana = manaCost != null && manaCost!.isNotEmpty;
    final cmcLabel = formatCmc(cmc);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (hasMana) ManaCostRow(manaCost!),
            if (cmcLabel.isNotEmpty) Text('CMC $cmcLabel', style: muted),
          ],
        ),
        if (colors.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Text('Color', style: muted),
              const SizedBox(width: AppSpacing.xs),
              ManaCostRow.fromSymbols(colors),
            ],
          ),
        ],
        if (_identityDiffers) ...[
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Text('Identity', style: muted),
              const SizedBox(width: AppSpacing.xs),
              ManaCostRow.fromSymbols(colorIdentity),
            ],
          ),
        ],
      ],
    );
  }
}

const assetDescriptionKey = Key('asset_description');

/// The owner's own copy of a catalog card: its description (the notes,
/// where voice mode puts "a little scuff on the top left corner") and the
/// pack's details (condition, finish, language…).
class _YourCopy extends ConsumerWidget {
  const _YourCopy({required this.asset, required this.pack});

  final Asset asset;
  final DomainPack pack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final notes = asset.notes?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: Text('Description', style: theme.textTheme.titleSmall),
            ),
            IconButton(
              tooltip: 'Edit description',
              onPressed: () => _editDescription(context, ref),
              icon: const Icon(Icons.edit_note),
            ),
          ],
        ),
        Text(
          notes.isEmpty
              ? 'Nothing yet. Tap the mic above and say what you notice, '
                    'like a scuff or a crease.'
              : notes,
          key: assetDescriptionKey,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: notes.isEmpty ? theme.colorScheme.onSurfaceVariant : null,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        PackAttributeForm(asset: asset, pack: pack),
      ],
    );
  }

  Future<void> _editDescription(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController(text: asset.notes ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Description'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: 'Wear, marks, where it came from…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (saved == null) {
      return;
    }
    final text = saved.trim();
    final result = await ref
        .read(assetServiceProvider)
        .editAsset(
          id: asset.id,
          change: (a) => a.copyWith(
            notes: text.isEmpty ? null : text,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
    if (context.mounted && result.isFailure) {
      showFailureSnackBar(context, result.failureOrNull!.message);
    }
  }
}
