import 'package:compass/theme/app_spacing.dart';
import 'package:compass/widgets/graph_tile.dart';
import 'package:compass/widgets/section_header.dart';
import 'package:flutter/material.dart';

/// First-run / empty-graph prompt: an icon, short copy and one or two add
/// actions, on a soft panel so it reads as a place to start, not an error.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.primaryLabel,
    required this.onPrimary,
    super.key,
    this.body,
    this.title,
    this.icon = Icons.explore_outlined,
    this.primaryIcon = Icons.add,
    this.secondaryLabel,
    this.onSecondary,
    this.secondaryIcon = Icons.add,
  });

  final String? title;
  final String? body;
  final IconData icon;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final IconData primaryIcon;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final IconData secondaryIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondaryLabel = this.secondaryLabel;
    final onSecondary = this.onSecondary;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xl,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconWell(icon: icon, size: 56, iconSize: 26),
            const SizedBox(height: AppSpacing.md),
            if (title != null) ...[
              Text(
                title!,
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            if (body != null) ...[
              Text(
                body!,
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                FilledButton.icon(
                  onPressed: onPrimary,
                  icon: Icon(primaryIcon, size: 20),
                  label: Text(primaryLabel),
                ),
                if (secondaryLabel != null && onSecondary != null)
                  OutlinedButton.icon(
                    onPressed: onSecondary,
                    icon: Icon(secondaryIcon, size: 20),
                    label: Text(secondaryLabel),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Ghost row that adds a child to a section; same footprint as a row card.
class AddRow extends StatelessWidget {
  const AddRow({
    required this.label,
    required this.onTap,
    super.key,
    this.icon = Icons.add,
  });

  final String label;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = Theme.of(context).brightness == Brightness.dark
        ? scheme.secondary
        : scheme.primary;
    final radius = BorderRadius.circular(AppRadius.lg - 2);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: CustomPaint(
        painter: DashedBorderPainter(
          color: scheme.outline,
          radius: AppRadius.lg - 2,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: SizedBox(
              height: 52,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, color: color),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A titled graph list. Rows sit under a counted header; the add action is
/// always the same ghost row, whether the list is empty or not.
class GraphChildSection extends StatelessWidget {
  const GraphChildSection({
    required this.title,
    required this.tiles,
    required this.addLabel,
    required this.onAdd,
    super.key,
  });

  final String title;
  final List<Widget> tiles;
  final String addLabel;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SectionHeader(
          title,
          count: tiles.isEmpty ? null : tiles.length,
          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
        ),
        ...tiles,
        AddRow(label: addLabel, onTap: onAdd),
      ],
    );
  }
}

/// Dashed rounded-rect outline for placeholders and add rows.
class DashedBorderPainter extends CustomPainter {
  DashedBorderPainter({
    required this.color,
    this.radius = 6,
    this.strokeWidth = 1.2,
  });

  final Color color;
  final double radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    const dash = 5.0;
    const gap = 4.0;
    final inset = strokeWidth / 2;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            inset,
            inset,
            size.width - strokeWidth,
            size.height - strokeWidth,
          ),
          Radius.circular(radius),
        ),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = distance + dash;
        canvas.drawPath(
          metric.extractPath(distance, next.clamp(0, metric.length)),
          paint,
        );
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.radius != radius ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
