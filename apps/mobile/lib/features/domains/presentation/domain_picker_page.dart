import 'package:compass/core/constants/app_constants.dart';
import 'package:compass/features/domains/application/domain_pack_registry.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/routing/routes.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/widgets/compass_mark.dart';
import 'package:compass/widgets/graph_tile.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Root launcher — pick an installed domain pack.
class DomainPickerPage extends ConsumerWidget {
  const DomainPickerPage({super.key});

  static Uri get moreDomainsUri =>
      Uri.https(AppConstants.domain, '/docs/domains');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final packsAsync = ref.watch(installedDomainPacksProvider);

    return Scaffold(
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
          child: packsAsync.when(
            data: (packs) => _PickerBody(packs: packs),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) =>
                Center(child: Text('Failed to load domains: $error')),
          ),
        ),
      ),
    );
  }
}

class _PickerBody extends ConsumerWidget {
  const _PickerBody({required this.packs});

  final List<DomainPack> packs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: AppSpacing.pagePadding,
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CompassMark(size: 32, color: theme.colorScheme.primary),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      AppConstants.appName,
                      style: theme.textTheme.headlineSmall,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
                Text(
                  'Select your domain',
                  style: theme.textTheme.displaySmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Each domain adds its own types, imports and catalog tools '
                  'on the same map of places. Install more from '
                  'Settings → Domain packs.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                ...packs.map(
                  (pack) => Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: _DomainCard(
                      pack: pack,
                      onTap: () async {
                        await ref
                            .read(activeModuleIdProvider.notifier)
                            .setModule(pack.moduleId);
                        if (context.mounted) {
                          context.go(AppRoutes.domainHomePath(pack.moduleId));
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Center(
                  child: TextButton.icon(
                    onPressed: () => _openMoreDomains(context),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Get more domains'),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openMoreDomains(BuildContext context) async {
    final launched = await launchUrl(
      DomainPickerPage.moreDomainsUri,
      mode: LaunchMode.externalApplication,
    );
    if (!context.mounted || launched) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Open ${DomainPickerPage.moreDomainsUri}')),
    );
  }
}

class _DomainCard extends StatelessWidget {
  const _DomainCard({
    required this.pack,
    required this.onTap,
  });

  final DomainPack pack;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: theme.colorScheme.surfaceContainerLow.withValues(alpha: 0.85),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.xl - 4),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md + 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconWell(
                icon: _iconForModule(pack.moduleId),
                size: 48,
                iconSize: 24,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pack.displayName,
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      pack.description,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.6,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconForModule(String moduleId) {
    return switch (moduleId) {
      'mtg' => Icons.style_outlined,
      'jewelry' => Icons.diamond_outlined,
      'clothing' => Icons.checkroom_outlined,
      'electronics' => Icons.devices_other_outlined,
      'tools' => Icons.build_outlined,
      _ => Icons.category_outlined,
    };
  }
}
