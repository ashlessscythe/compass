import 'dart:io';

import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/errors/failures.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/catalog/application/catalog_providers.dart';
import 'package:compass/features/catalog/domain/card_printing.dart';
import 'package:compass/features/catalog/infrastructure/card_image_cache.dart';
import 'package:compass/features/catalog/presentation/card_details_sheet.dart';
import 'package:compass/features/catalog/presentation/catalog_match_actions.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/widgets/card_zoom_viewer.dart';
import 'package:compass/widgets/name_prompt.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Applies [printing] to the item.
///
/// Returns an error message, or null on success.
typedef ApplyPrinting = Future<String?> Function(CardPrinting printing);

/// Loads an image for one face of [printing]. Null means "show a placeholder".
typedef PrintingImageLoader =
    Future<File?> Function(
      CardPrinting printing,
      CardImageSize size,
      int faceIndex,
    );

Future<void> showCardPrintingsSheet(
  BuildContext context,
  WidgetRef ref, {
  required Asset asset,
  required CardPrinting current,
  required bool catalogEnabled,
}) {
  final oracleId = current.oracleId;
  if (oracleId == null || oracleId.isEmpty) {
    return Future.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      return CardPrintingsSheet(
        currentId: current.id,
        oracleId: oracleId,
        catalogEnabled: catalogEnabled,
        onApply: (printing) async {
          final result = await ref
              .read(cardMatchServiceProvider)
              .bindPrinting(asset, printing);
          return result.failureOrNull?.message;
        },
      );
    },
  );
}

/// Printing-specific facts shown when previewing an alternate printing.
List<CardStatRow> printingPreviewRows(CardPrinting printing) {
  final details = printing.details;
  final rows = <CardStatRow>[];

  void add(String label, String? value) {
    if (value != null && value.trim().isNotEmpty) {
      rows.add(CardStatRow(label, value.trim()));
    }
  }

  final setName = printing.setName;
  add(
    'Set',
    setName != null && setName.isNotEmpty
        ? '$setName (${printing.setCode.toUpperCase()})'
        : printing.setCode.toUpperCase(),
  );
  add('Collector number', '#${printing.collectorNumber}');
  if (printing.rarity != null) {
    add('Rarity', titleCase(printing.rarity!));
  }
  add('Artist', printing.artist);
  add('Released', details?.releasedAt);
  if (details != null && details.finishes.isNotEmpty) {
    add('Finishes', details.finishes.map(titleCase).join(', '));
  }
  final treatments = <String>[
    if (details?.fullArt ?? false) 'full art',
    if (details?.textless ?? false) 'textless',
    if (details?.variation ?? false) 'variation',
    ...?details?.frameEffects.map((e) => e.replaceAll('_', ' ')),
  ];
  if (treatments.isNotEmpty) {
    add('Treatment', treatments.join(', '));
  }
  final frame = [
    if (details?.frame != null) details!.frame!,
    if (details?.borderColor != null) '${details!.borderColor} border',
  ];
  if (frame.isNotEmpty) {
    add('Frame', frame.join(', '));
  }
  if (details != null && details.isPromoLike) {
    add(
      'Promo',
      details.promoTypes.isEmpty
          ? 'Yes'
          : details.promoTypes.map((e) => e.replaceAll('_', ' ')).join(', '),
    );
  }
  final lang = details?.lang;
  if (lang != null && lang != 'en') {
    add('Language', lang.toUpperCase());
  }
  if (details != null) {
    final prices = <String>[
      if (details.usd != null) 'USD ${details.usd}',
      if (details.usdFoil != null) 'foil ${details.usdFoil}',
      if (details.eur != null) 'EUR ${details.eur}',
    ];
    if (prices.isNotEmpty) {
      add('Scryfall prices', prices.join(' · '));
    }
  }
  return rows;
}

/// Lists the printings that share an oracle id. Tapping one opens a preview;
/// only the preview's apply button changes the item.
class CardPrintingsSheet extends ConsumerStatefulWidget {
  const CardPrintingsSheet({
    required this.currentId,
    required this.oracleId,
    required this.catalogEnabled,
    required this.onApply,
    this.imageLoader,
    super.key,
  });

  final String currentId;
  final String oracleId;
  final bool catalogEnabled;
  final ApplyPrinting onApply;

  /// Defaults to the shared card image cache.
  final PrintingImageLoader? imageLoader;

  @override
  ConsumerState<CardPrintingsSheet> createState() => _CardPrintingsSheetState();
}

class _CardPrintingsSheetState extends ConsumerState<CardPrintingsSheet> {
  late Future<List<CardPrinting>> _printings;
  var _networkFailed = false;
  var _applying = false;
  CardPrinting? _preview;

  @override
  void initState() {
    super.initState();
    _printings = _load();
  }

  Future<File?> _loadImage(
    CardPrinting printing,
    CardImageSize size,
    int faceIndex,
  ) {
    final custom = widget.imageLoader;
    if (custom != null) {
      return custom(printing, size, faceIndex);
    }
    return loadCardImage(
      ref,
      scryfallId: printing.id,
      size: size,
      faceIndex: faceIndex,
      urlOverride: cardImageUrl(printing, faceIndex, size),
    );
  }

  Future<List<CardPrinting>> _load() async {
    final catalog = ref.read(mtgCardCatalogProvider);
    final local = await catalog.listPrints(
      widget.oracleId,
      allowNetwork: false,
    );
    if (!widget.catalogEnabled) {
      _networkFailed = local.length <= 1;
      return local;
    }
    try {
      final remote = await catalog.listPrints(widget.oracleId);
      if (remote.length > 1 || remote.length > local.length) {
        _networkFailed = false;
        return remote;
      }
      _networkFailed = remote.isEmpty && local.length <= 1;
      return remote.isEmpty ? local : remote;
    } on Object {
      _networkFailed = local.length <= 1;
      return local;
    }
  }

  Future<void> _apply(CardPrinting printing) async {
    if (_applying) {
      return;
    }
    setState(() => _applying = true);
    final error = await widget.onApply(printing);
    if (!mounted) {
      return;
    }
    if (error != null) {
      setState(() => _applying = false);
      showFailureSnackBar(context, error);
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, controller) {
        return SafeArea(
          child: preview == null
              ? _buildList(context, controller)
              : _PrintingPreview(
                  printing: preview,
                  isCurrent: preview.id == widget.currentId,
                  applying: _applying,
                  controller: controller,
                  loadImage: _loadImage,
                  onBack: () => setState(() => _preview = null),
                  onApply: () => _apply(preview),
                ),
        );
      },
    );
  }

  Widget _buildList(BuildContext context, ScrollController controller) {
    final theme = Theme.of(context);
    return FutureBuilder(
      future: _printings,
      builder: (context, snapshot) {
        final items = snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.xxs,
              ),
              child: Text(
                'Other printings',
                style: theme.textTheme.titleMedium,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Text(
                'Tap a printing to preview it.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (snapshot.connectionState != ConnectionState.done)
              const LinearProgressIndicator(),
            if (_networkFailed && (items == null || items.length <= 1))
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm,
                ),
                child: Text(
                  'Need network to load other printings.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            Expanded(
              child: items == null
                  ? const SizedBox.shrink()
                  : ListView.builder(
                      controller: controller,
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final printing = items[index];
                        return _PrintingTile(
                          printing: printing,
                          selected: printing.id == widget.currentId,
                          loadImage: _loadImage,
                          onTap: () => setState(() => _preview = printing),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

String _setLabel(CardPrinting printing) {
  final name = printing.setName;
  return name != null && name.isNotEmpty
      ? name
      : printing.setCode.toUpperCase();
}

class _PrintingTile extends StatelessWidget {
  const _PrintingTile({
    required this.printing,
    required this.selected,
    required this.loadImage,
    required this.onTap,
  });

  final CardPrinting printing;
  final bool selected;
  final PrintingImageLoader loadImage;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final finishes = printing.details?.finishes ?? const <String>[];
    final subtitleParts = <String>[
      printing.setCode.toUpperCase(),
      '#${printing.collectorNumber}',
      if (printing.rarity != null && printing.rarity!.isNotEmpty)
        titleCase(printing.rarity!),
      if (finishes.isNotEmpty) finishes.map(titleCase).join('/'),
      if (printing.artist != null && printing.artist!.isNotEmpty)
        printing.artist!,
    ];
    final promo = printing.details?.isPromoLike ?? false;

    return ListTile(
      selected: selected,
      onTap: onTap,
      leading: _PrintingImage(
        printing: printing,
        size: CardImageSize.small,
        loadImage: loadImage,
        width: 40,
        height: 56,
      ),
      title: Text(_setLabel(printing)),
      subtitle: Text(subtitleParts.join(' · ')),
      trailing: selected
          ? Icon(Icons.check, color: theme.colorScheme.primary)
          : promo
          ? const Chip(
              label: Text('Promo'),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
            )
          : const Icon(Icons.chevron_right),
    );
  }
}

class _PrintingPreview extends StatefulWidget {
  const _PrintingPreview({
    required this.printing,
    required this.isCurrent,
    required this.applying,
    required this.controller,
    required this.loadImage,
    required this.onBack,
    required this.onApply,
  });

  final CardPrinting printing;
  final bool isCurrent;
  final bool applying;
  final ScrollController controller;
  final PrintingImageLoader loadImage;
  final VoidCallback onBack;
  final VoidCallback onApply;

  @override
  State<_PrintingPreview> createState() => _PrintingPreviewState();
}

class _PrintingPreviewState extends State<_PrintingPreview> {
  var _face = 0;

  void _openZoom() {
    final printing = widget.printing;
    final count = printing.isMultiFace ? printing.faces.length : 1;
    showCardZoomViewer(
      context,
      title: _setLabel(printing),
      initialFace: _face,
      faces: [
        for (var i = 0; i < count; i++)
          CardZoomFace(
            preview: cardZoomImageFromFile(
              widget.loadImage(printing, CardImageSize.normal, i),
            ),
            hd: cardZoomImageFromFile(
              widget.loadImage(printing, CardImageSize.large, i),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final printing = widget.printing;
    final rows = printingPreviewRows(printing);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs,
            0,
            AppSpacing.lg,
            AppSpacing.xs,
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back to printings',
                icon: const Icon(Icons.arrow_back),
                onPressed: widget.applying ? null : widget.onBack,
              ),
              Expanded(
                child: Text(
                  _setLabel(printing),
                  style: theme.textTheme.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        if (widget.applying) const LinearProgressIndicator(),
        Expanded(
          child: ListView(
            controller: widget.controller,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            children: [
              Center(
                child: Semantics(
                  button: true,
                  label: 'Zoom card art',
                  child: GestureDetector(
                    key: const ValueKey('printing-preview-art'),
                    onTap: _openZoom,
                    child: Stack(
                      children: [
                        _PrintingImage(
                          key: ValueKey('${printing.id}-$_face'),
                          printing: printing,
                          size: CardImageSize.normal,
                          faceIndex: _face,
                          loadImage: widget.loadImage,
                          width: 244,
                          height: 340,
                          radius: 12,
                        ),
                        const Positioned(
                          right: 8,
                          bottom: 8,
                          child: CardZoomHint(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (printing.isMultiFace)
                Center(
                  child: TextButton.icon(
                    onPressed: () => setState(
                      () => _face = (_face + 1) % printing.faces.length,
                    ),
                    icon: const Icon(Icons.flip),
                    label: const Text('Flip'),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              for (final row in rows) ...[
                Text(
                  row.label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(row.value, style: theme.textTheme.bodyMedium),
                const SizedBox(height: AppSpacing.md),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: widget.applying ? null : widget.onBack,
                  child: const Text('Back'),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: FilledButton(
                  onPressed: widget.isCurrent || widget.applying
                      ? null
                      : widget.onApply,
                  child: Text(
                    widget.isCurrent ? 'Current printing' : 'Use this printing',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PrintingImage extends StatefulWidget {
  const _PrintingImage({
    required this.printing,
    required this.size,
    required this.loadImage,
    required this.width,
    required this.height,
    this.faceIndex = 0,
    this.radius = 4,
    super.key,
  });

  final CardPrinting printing;
  final CardImageSize size;
  final PrintingImageLoader loadImage;
  final double width;
  final double height;
  final int faceIndex;
  final double radius;

  @override
  State<_PrintingImage> createState() => _PrintingImageState();
}

class _PrintingImageState extends State<_PrintingImage> {
  late final Future<File?> _file = widget.loadImage(
    widget.printing,
    widget.size,
    widget.faceIndex,
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: _file,
      builder: (context, snapshot) {
        final file = snapshot.data;
        return ClipRRect(
          borderRadius: BorderRadius.circular(widget.radius),
          child: SizedBox(
            width: widget.width,
            height: widget.height,
            child: file == null
                ? ColoredBox(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: const Icon(Icons.style_outlined, size: 20),
                  )
                : Image.file(file, fit: BoxFit.cover),
          ),
        );
      },
    );
  }
}
