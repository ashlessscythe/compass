import 'package:compass/theme/app_spacing.dart';
import 'package:compass/theme/app_typography.dart';
import 'package:flutter/material.dart';

/// Quiet uppercase label that opens a group of rows, with an optional count.
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    super.key,
    this.count,
    this.trailing,
    this.padding = const EdgeInsets.only(
      top: AppSpacing.lg,
      bottom: AppSpacing.xs,
    ),
  });

  final String title;
  final int? count;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall;

    return Padding(
      padding: padding,
      child: Row(
        children: [
          Semantics(
            header: true,
            child: Text(title.toUpperCase(), style: style),
          ),
          if (count != null) ...[
            const SizedBox(width: AppSpacing.xs),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadius.xl),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                child: Text(
                  '$count',
                  style: style?.copyWith(
                    letterSpacing: 0,
                    fontFeatures: AppTypography.tabular,
                  ),
                ),
              ),
            ),
          ],
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// iOS-style grouped list: a [SectionHeader] over one card whose rows are
/// separated by inset hairlines.
class GroupedSection extends StatelessWidget {
  const GroupedSection({
    required this.title,
    required this.children,
    super.key,
    this.footer,
  });

  final String title;
  final List<Widget> children;

  /// Optional note under the card.
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SectionHeader(title),
        Material(
          color: scheme.surfaceContainerLow.withValues(alpha: 0.85),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTileTheme.merge(
            shape: const RoundedRectangleBorder(),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const Divider(indent: 56),
                  children[i],
                ],
              ],
            ),
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.md,
              0,
            ),
            child: Text(footer!, style: theme.textTheme.bodySmall),
          ),
      ],
    );
  }
}
