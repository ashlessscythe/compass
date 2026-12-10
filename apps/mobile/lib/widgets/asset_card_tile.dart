import 'dart:io';

import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/features/catalog/application/catalog_prefs.dart';
import 'package:compass/features/catalog/infrastructure/card_image_cache.dart';
import 'package:compass/features/catalog/presentation/catalog_match_actions.dart';
import 'package:compass/features/catalog/domain/mtg_metadata_keys.dart';
import 'package:compass/features/domains/application/domain_asset_catalog.dart';
import 'package:compass/features/domains/application/domain_pack_registry.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/theme/app_typography.dart';
import 'package:compass/widgets/empty_state.dart';
import 'package:compass/widgets/graph_tile.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Container-list row; shows Scryfall match UI only for catalog-backed assets.
class AssetCardTile extends ConsumerWidget {
  const AssetCardTile({
    required this.asset,
    required this.onTap,
    required this.onMatch,
    super.key,
  });

  final Asset asset;
  final VoidCallback onTap;
  final VoidCallback onMatch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final catalogPack = ref.watch(assetCatalogPackProvider(asset));
    final showCatalog = catalogPack != null;
    final chevron = Icon(
      Icons.chevron_right,
      size: 20,
      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
    );

    Widget row({required Widget thumb, required Widget trailing}) {
      return RowCard(
        onTap: onTap,
        child: Row(
          children: [
            thumb,
            const SizedBox(width: AppSpacing.sm + 2),
            Expanded(
              child: Text(
                asset.name,
                style: theme.textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (asset.quantity > 1) ...[
              const SizedBox(width: AppSpacing.xs),
              QuantityBadge(quantity: asset.quantity),
            ],
            const SizedBox(width: AppSpacing.xxs),
            trailing,
          ],
        ),
      );
    }

    if (!showCatalog) {
      return row(
        thumb: IconWell(
          icon: assetIconForModule(ref.watch(activeModuleIdProvider)),
          muted: true,
        ),
        trailing: chevron,
      );
    }

    final enabled = ref.watch(catalogEnabledProvider);
    final scryfallId = MtgMetadataKeys.scryfallIdOf(asset.metadata.values);
    final matched = scryfallId != null;

    return row(
      thumb: _CatalogThumb(scryfallId: scryfallId),
      trailing: matched
          ? chevron
          : TextButton(
              onPressed: enabled ? onMatch : null,
              child: const Text('Match'),
            ),
    );
  }
}

/// Compact "×4" pill for stacked copies.
class QuantityBadge extends StatelessWidget {
  const QuantityBadge({required this.quantity, super.key});

  final int quantity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          '×$quantity',
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurface,
            fontWeight: FontWeight.w600,
            fontFeatures: AppTypography.tabular,
          ),
        ),
      ),
    );
  }
}

class _CatalogThumb extends ConsumerWidget {
  const _CatalogThumb({this.scryfallId});

  final String? scryfallId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    if (scryfallId == null) {
      return CustomPaint(
        painter: DashedBorderPainter(color: theme.colorScheme.outline),
        child: SizedBox(
          width: 40,
          height: 56,
          child: Icon(
            Icons.style_outlined,
            size: 20,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
          ),
        ),
      );
    }

    return FutureBuilder<File?>(
      future: loadCardImage(
        ref,
        scryfallId: scryfallId!,
        size: CardImageSize.small,
      ),
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file != null) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.file(
              file,
              width: 40,
              height: 56,
              fit: BoxFit.cover,
            ),
          );
        }
        return Container(
          width: 40,
          height: 56,
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(AppRadius.xs),
          ),
          child: Icon(
            Icons.style_outlined,
            size: 18,
            color: theme.colorScheme.onPrimaryContainer,
          ),
        );
      },
    );
  }
}
