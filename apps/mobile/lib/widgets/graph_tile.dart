import 'package:compass/theme/app_spacing.dart';
import 'package:flutter/material.dart';

/// Rounded tinted square that holds a row's icon.
class IconWell extends StatelessWidget {
  const IconWell({
    required this.icon,
    super.key,
    this.size = 40,
    this.iconSize = 20,
    this.muted = false,
  });

  final IconData icon;
  final double size;
  final double iconSize;

  /// Neutral instead of accent-tinted, for secondary rows.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: muted ? scheme.surfaceContainerHighest : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(
        icon,
        size: iconSize,
        color: muted ? scheme.onSurfaceVariant : scheme.onPrimaryContainer,
      ),
    );
  }
}

/// The card surface every list row in the graph shares.
class RowCard extends StatelessWidget {
  const RowCard({
    required this.child,
    super.key,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm + 2,
      vertical: AppSpacing.sm - 2,
    ),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppRadius.lg - 2);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Material(
        color: scheme.surfaceContainerLow.withValues(alpha: 0.85),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

class GraphTile extends StatelessWidget {
  const GraphTile({
    required this.title,
    required this.onTap,
    super.key,
    this.subtitle,
    this.icon = Icons.place_outlined,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final VoidCallback onTap;

  /// Shown before the chevron, e.g. a count.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showSubtitle = subtitle != null && subtitle != title;

    return RowCard(
      onTap: onTap,
      child: Row(
        children: [
          IconWell(icon: icon),
          const SizedBox(width: AppSpacing.sm + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (showSubtitle) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.xs),
            trailing!,
          ],
          const SizedBox(width: AppSpacing.xxs),
          Icon(
            Icons.chevron_right,
            size: 20,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
          ),
        ],
      ),
    );
  }
}

/// The icon that stands for an item in a domain, e.g. a gem for jewelry.
IconData assetIconForModule(String? moduleId) => switch (moduleId) {
  'jewelry' => Icons.diamond_outlined,
  'clothing' => Icons.checkroom_outlined,
  'electronics' => Icons.devices_other_outlined,
  'mtg' => Icons.style_outlined,
  'tools' => Icons.build_outlined,
  _ => Icons.inventory_2_outlined,
};
