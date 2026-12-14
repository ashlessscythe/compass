import 'dart:async';

import 'package:compass/core/domain/entities/container.dart' as graph;
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/core/errors/failures.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/assets/application/asset_service.dart';
import 'package:compass/features/assist/application/assist_providers.dart';
import 'package:compass/features/assist/application/assist_service.dart';
import 'package:compass/features/assist/domain/assist_command.dart';
import 'package:compass/features/assist/domain/assist_details.dart';
import 'package:compass/features/assist/domain/assist_request.dart';
import 'package:compass/features/catalog/application/catalog_prefs.dart';
import 'package:compass/features/catalog/application/catalog_providers.dart';
import 'package:compass/features/containers/application/container_service.dart';
import 'package:compass/features/domains/application/domain_pack_registry.dart';
import 'package:compass/features/domains/application/module_scope.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/locations/application/location_service.dart';
import 'package:compass/features/quick_add/application/quick_add_service.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/quick_add/domain/quick_add_suggestions.dart';
import 'package:compass/features/voice/domain/voice_world.dart';
import 'package:compass/features/voice/presentation/voice_mode_page.dart';
import 'package:compass/routing/routes.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/widgets/graph_tile.dart';
import 'package:compass/widgets/move_target_picker.dart';
import 'package:compass/widgets/name_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Key for the quick add sheet body (widget tests).
const quickAddSheetKey = Key('quick_add_sheet');
const quickAddFieldKey = Key('quick_add_field');
const quickAddSubmitKey = Key('quick_add_submit');

/// The "Quick add" button pages put in their corner, with the voice mode
/// mic above it.
class QuickAddButton extends StatelessWidget {
  const QuickAddButton({required this.scope, super.key});

  final QuickAddScope scope;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        FloatingActionButton.small(
          key: voiceModeButtonKey,
          heroTag: null,
          tooltip: 'Voice mode',
          onPressed: () => openVoiceMode(context, scope: scope),
          child: const Icon(Icons.mic_none),
        ),
        const SizedBox(height: AppSpacing.sm),
        FloatingActionButton.extended(
          key: const Key('quick_add_button'),
          heroTag: null,
          onPressed: () => openQuickAdd(context, scope: scope),
          icon: const Icon(Icons.bolt),
          label: const Text('Quick add'),
        ),
      ],
    );
  }
}

/// Opens the sheet, then opens or announces what it made.
Future<void> openQuickAdd(
  BuildContext context, {
  QuickAddScope scope = const QuickAddScope.home(),
}) async {
  final outcome = await showModalBottomSheet<QuickAddOutcome>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: QuickAddSheet(scope: scope),
    ),
  );
  if (outcome == null || !context.mounted) {
    return;
  }

  final route = switch (outcome.kind) {
    QuickAddKind.item => AppRoutes.assetPath(outcome.id),
    QuickAddKind.container => AppRoutes.containerPath(outcome.id),
    QuickAddKind.place => AppRoutes.locationPath(outcome.id),
  };

  // One item opens straight to its details; an existing match opens too.
  if (!outcome.isList &&
      (outcome.kind == QuickAddKind.item || outcome.created == 0)) {
    await context.push(route);
    return;
  }

  // A list stays on this page; offer the page it went to if that's elsewhere.
  final String? openRoute;
  if (outcome.isList) {
    final here =
        outcome.whereId != null &&
        (outcome.whereId == scope.containerId ||
            outcome.whereId == scope.locationId);
    openRoute = outcome.whereId == null || here
        ? null
        : outcome.whereKind == QuickAddNodeKind.container
        ? AppRoutes.containerPath(outcome.whereId!)
        : AppRoutes.locationPath(outcome.whereId!);
  } else {
    openRoute = route;
  }

  final where = outcome.whereLabel == null ? '' : ' to ${outcome.whereLabel}';
  final parents = outcome.created - outcome.names.length;
  final extra = parents > 0 ? ' (+$parents new along the way)' : '';
  final what = outcome.isList ? _joinNames(outcome.names) : outcome.name;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('Added $what$where$extra'),
        action: openRoute == null
            ? null
            : SnackBarAction(
                label: 'Open',
                onPressed: () => context.push(openRoute!),
              ),
      ),
    );
}

/// Looks new items up in the pack's catalog (Scryfall for cards) in the
/// background; pages fill in when a match lands, and a typed name takes the
/// catalog's spelling.
void matchNewItemsInBackground(
  WidgetRef ref,
  QuickAddOutcome outcome,
  DomainPack? pack,
) {
  if (outcome.assets.isEmpty ||
      pack?.providers.catalog?.id != 'scryfall' ||
      !ref.read(catalogEnabledProvider)) {
    return;
  }
  final matcher = ref.read(cardMatchServiceProvider);
  final assets = ref.read(assetServiceProvider);
  unawaited(() async {
    for (final asset in outcome.assets) {
      final printing = (await matcher.matchAsset(asset)).valueOrNull;
      if (printing != null && printing.name != asset.name) {
        await assets.renameAsset(id: asset.id, name: printing.name);
      }
    }
  }());
}

/// "Bracelet, Ring and Pendant".
String _joinNames(List<String> names) {
  if (names.length < 2) {
    return names.join();
  }
  return '${names.sublist(0, names.length - 1).join(', ')} '
      'and ${names.last}';
}

class QuickAddSheet extends HookConsumerWidget {
  const QuickAddSheet({required this.scope, super.key});

  final QuickAddScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final controller = useTextEditingController();
    final focusNode = useFocusNode();
    final showHelp = useState(false);
    final pins = useState<Map<int, String>>(const {});
    final busy = useState(false);
    // Where the user tapped to put things, overriding the page.
    final picked = useState<QuickAddNode?>(null);
    // Smart fill: details the model heard, saved after the add.
    final smartBusy = useState(false);
    final smartDetails = useState<AssistDetails?>(null);
    useListenable(controller);
    final smartRoute =
        ref.watch(assistRouteProvider).valueOrNull ?? AssistRoute.none;

    final locations =
        ref.watch(locationsListProvider).valueOrNull ?? const <Location>[];
    final containers =
        ref.watch(containersListProvider).valueOrNull ??
        const <graph.Container>[];
    final moduleId = ref.watch(activeModuleIdProvider);
    final activePack = moduleId == null
        ? null
        : ref
              .watch(domainPackRegistryProvider)
              .valueOrNull
              ?.packForModule(
                moduleId,
              );
    final allAssets = ref.watch(assetsListProvider).valueOrNull ?? const [];
    final counts = useMemoized(() {
      final out = <String, int>{};
      for (final a in allAssets) {
        final key = a.containerId != null
            ? 'container:${a.containerId}'
            : a.locationId != null
            ? 'place:${a.locationId}'
            : null;
        if (key != null) {
          out[key] = (out[key] ?? 0) + 1;
        }
      }
      return out;
    }, [allAssets]);

    final resolver = useMemoized(
      () => QuickAddResolver(locations: locations, containers: containers),
      [locations, containers],
    );
    final where = picked.value;
    final effectiveScope = where == null
        ? scope
        : where.kind == QuickAddNodeKind.container
        ? QuickAddScope(containerId: where.id)
        : QuickAddScope(locationId: where.id);
    final command = parseQuickAdd(controller.text);
    final plan = command == null
        ? null
        : resolver.resolve(command, scope: effectiveScope, pins: pins.value);
    final whereChoices = resolver.allNodes;

    Future<void> searchWhere() async {
      final key = await pickMoveDestination(
        context,
        title: 'Where should it go?',
        destinations: [
          for (final node in whereChoices)
            MoveDestination(
              key: node.key,
              label: node.name,
              subtitle: node.path,
              icon: _nodeIcon(node.kind),
            ),
        ],
      );
      if (key != null) {
        picked.value = whereChoices.firstWhere((n) => n.key == key.key);
      }
    }

    final names = useMemoized(
      () => _relevantNames(scope, locations, containers),
      [scope, locations, containers],
    );
    final chips = quickAddSuggestions(
      controller.text,
      names: names,
      voice: activePack?.voice ?? DomainPackVoice.fallback,
    );

    final here =
        where?.name ??
        (scope.containerId != null
            ? containers
                  .where((c) => c.id == scope.containerId)
                  .firstOrNull
                  ?.name
            : locations
                  .where((l) => l.id == scope.locationId)
                  .firstOrNull
                  ?.name);

    void setText(String value, {AssistDetails? details}) {
      controller.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
      pins.value = const {};
      smartDetails.value = details;
      focusNode.requestFocus();
    }

    final words = controller.text.trim().isEmpty
        ? 0
        : controller.text.trim().split(RegExp(r'\s+')).length;
    // Offered for long, rambling text, or when the rules can't plan it.
    final offerSmart =
        smartRoute != AssistRoute.none &&
        smartDetails.value == null &&
        words >= 3 &&
        (words >= 7 ||
            plan == null ||
            (plan.problem != null && !plan.needsWhere));

    Future<void> smartFill() async {
      if (smartBusy.value) {
        return;
      }
      smartBusy.value = true;
      final world = VoiceWorld(
        locations: locations,
        containers: containers,
        assets: filterAssetsForModule(
          allAssets,
          activePack,
          activeModuleId: moduleId,
        ),
        pack: activePack,
      );
      final scopeNode = effectiveScope.containerId != null
          ? world.nodeFor(
              QuickAddNodeKind.container,
              effectiveScope.containerId!,
            )
          : effectiveScope.locationId != null
          ? world.nodeFor(QuickAddNodeKind.place, effectiveScope.locationId!)
          : null;
      final result = await ref
          .read(assistServiceProvider)
          .interpret(
            AssistRequest.fromWorld(
              world,
              controller.text,
              mode: AssistMode.quickAdd,
              focus: scopeNode,
            ),
          );
      if (!context.mounted) {
        return;
      }
      smartBusy.value = false;
      final command = result.command;
      final sentence = command.addSentence;
      final limit = result.limit;
      if (limit != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              limit.daily
                  ? 'Today’s smart fills are used up'
                        '${limit.perDay == null ? '' : ' (${limit.perDay} a day)'}'
                        '.${limit.pro ? '' : ' Pro gets more.'}'
                  : 'Too many smart fills at once. Try again in a minute.',
            ),
          ),
        );
        return;
      }
      if (sentence == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Couldn’t work that out. Try “add my ring to the black case”.',
            ),
          ),
        );
        return;
      }
      setText(
        sentence,
        details:
            command.items.length == 1 && command.itemKind == AssistItemKind.item
            ? assistDetailsOf(command)
            : null,
      );
    }

    Future<void> submit() async {
      var current = plan;
      if (current == null || busy.value) {
        return;
      }
      // Ask about each name that matches more than one thing, in order.
      while (current != null && current.needsChoice) {
        final step = current.steps.firstWhere(
          (s) => s.status == QuickAddStepStatus.choose,
        );
        final picked = await _pick(context, step, counts);
        if (picked == null || !context.mounted) {
          return;
        }
        pins.value = {...pins.value, step.segment: picked};
        current = resolver.resolve(
          current.command,
          scope: effectiveScope,
          pins: pins.value,
        );
      }
      if (current == null || !current.canRun) {
        return;
      }
      busy.value = true;
      final pack = activePack;
      final result = await ref
          .read(quickAddServiceProvider)
          .run(
            current,
            moduleId: moduleId,
            assetTypeId: pack?.defaultAssetTypeId,
          );
      if (!context.mounted) {
        return;
      }
      busy.value = false;
      final outcome = result.valueOrNull;
      if (outcome == null) {
        showFailureSnackBar(context, result.failureOrNull!.message);
        return;
      }
      final details = smartDetails.value;
      if (details != null && outcome.assets.length == 1) {
        await ref
            .read(assetServiceProvider)
            .editAsset(
              id: outcome.assets.single.id,
              change: (a) => applyAssistDetails(a, details, pack).item,
            );
      }
      matchNewItemsInBackground(ref, outcome, pack);
      if (!context.mounted) {
        return;
      }
      Navigator.of(context).pop(outcome);
    }

    Future<void> pickStep(QuickAddStep step) async {
      final picked = await _pick(context, step, counts);
      if (picked != null) {
        pins.value = {...pins.value, step.segment: picked};
      }
    }

    return SafeArea(
      child: SingleChildScrollView(
        key: quickAddSheetKey,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconWell(icon: Icons.bolt, size: 36, iconSize: 20),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Quick add', style: theme.textTheme.titleMedium),
                      if (here != null)
                        Text(
                          'Into $here unless you say where',
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('quick_add_help'),
                  tooltip: showHelp.value ? 'Hide tips' : 'How this works',
                  isSelected: showHelp.value,
                  onPressed: () => showHelp.value = !showHelp.value,
                  icon: const Icon(Icons.info_outline),
                  selectedIcon: const Icon(Icons.info),
                ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              child: showHelp.value
                  ? const _HelpPanel()
                  : const SizedBox(width: double.infinity),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: quickAddFieldKey,
              controller: controller,
              focusNode: focusNode,
              autofocus: true,
              autocorrect: false,
              textInputAction: TextInputAction.go,
              decoration: InputDecoration(
                hintText: here == null
                    ? 'make a blue box in my kitchen'
                    : 'add my ring',
                prefixIcon: const Icon(Icons.edit_note),
                suffixIcon: controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        onPressed: () => setText(''),
                        icon: const Icon(Icons.close),
                      ),
              ),
              onChanged: (_) {
                if (pins.value.isNotEmpty) {
                  pins.value = const {};
                }
                // Typing over a smart fill drops the details it heard.
                if (smartDetails.value != null) {
                  smartDetails.value = null;
                }
              },
              onSubmitted: (_) => submit(),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Type it like you’d say it. Anything missing gets made '
              'for you, after you confirm.',
              style: theme.textTheme.bodySmall,
            ),
            if (offerSmart || smartBusy.value) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('quick_add_smart_fill'),
                  onPressed: smartBusy.value ? null : smartFill,
                  icon: smartBusy.value
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome, size: 18),
                  label: Text(
                    smartRoute == AssistRoute.onDevice
                        ? 'Smart fill (on this phone)'
                        : 'Smart fill',
                  ),
                ),
              ),
            ],
            if (smartDetails.value case final details?) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Also saves ${assistDetailsPhrase(details, activePack)}.',
                key: const Key('quick_add_smart_details'),
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (chips.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs + 2,
                children: [
                  for (final chip in chips)
                    WordTile(
                      label: chip.label,
                      tone: chip.tone,
                      onTap: () => setText(chip.result),
                    ),
                ],
              ),
            ],
            if (plan != null) ...[
              const SizedBox(height: AppSpacing.md),
              _PlanPreview(
                plan: plan,
                onPick: pickStep,
                recent: whereChoices
                    .where((n) => n.kind == QuickAddNodeKind.container)
                    .take(4)
                    .toList(growable: false),
                onWhere: (node) => picked.value = node,
                onSearchWhere: searchWhere,
                counts: counts,
                onChoose: (step, node) =>
                    pins.value = {...pins.value, step.segment: node.key},
              ),
            ],
            if (plan?.problem != null && !plan!.needsWhere) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                plan.problem!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.error,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              key: quickAddSubmitKey,
              onPressed: plan == null || !plan.canRun || busy.value
                  ? null
                  : submit,
              icon: busy.value
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(_buttonIcon(plan)),
              label: Text(_buttonLabel(plan)),
            ),
          ],
        ),
      ),
    );
  }
}

String _buttonLabel(QuickAddPlan? plan) {
  if (plan != null && plan.needsWhere) {
    return 'Pick where first';
  }
  if (plan == null || !plan.canRun) {
    return 'Add';
  }
  if (plan.existingSubject != null) {
    return 'Open ${plan.existingSubject!.name}';
  }
  if (plan.needsChoice) {
    final step = plan.steps.firstWhere(
      (s) => s.status == QuickAddStepStatus.choose,
    );
    return 'Pick which ${step.name.toLowerCase()}';
  }
  final extra = plan.newParents;
  final count = plan.command.entries.length;
  if (extra == 0) {
    if (count > 1) {
      final noun = switch (plan.command.kind) {
        QuickAddKind.item => 'items',
        QuickAddKind.container => 'containers',
        QuickAddKind.place => 'places',
      };
      return 'Add $count $noun';
    }
    return plan.command.kind == QuickAddKind.item
        ? 'Add and fill in details'
        : 'Add';
  }
  return 'Create ${extra + count} new';
}

IconData _buttonIcon(QuickAddPlan? plan) {
  if (plan?.existingSubject != null) {
    return Icons.arrow_forward;
  }
  if (plan?.needsChoice ?? false) {
    return Icons.call_split;
  }
  return Icons.check;
}

Future<String?> _pick(
  BuildContext context,
  QuickAddStep step,
  Map<String, int> counts,
) async {
  final picked = await pickMoveDestination(
    context,
    title:
        'You have ${step.candidates.length} '
        '${_plural(step.name.toLowerCase())}. Which one?',
    destinations: [
      for (final node in step.candidates)
        MoveDestination(
          key: node.key,
          label: node.name,
          subtitle: _withCount(node.path, counts[node.key]),
          icon: _nodeIcon(node.kind),
        ),
    ],
  );
  return picked?.key;
}

String _plural(String noun) {
  if (noun.endsWith('s') || noun.endsWith('x') || noun.endsWith('ch')) {
    return '${noun}es';
  }
  return '${noun}s';
}

String _withCount(String text, int? count) {
  if (count == null || count == 0) {
    return '$text · empty';
  }
  return '$text · $count ${count == 1 ? 'item' : 'items'}';
}

/// "Bedroom / Dresser" for "Bedroom / Dresser / Drawer": where it sits.
String _parentPath(QuickAddNode node) {
  final parts = node.path.split(' / ');
  return parts.length > 1
      ? parts.sublist(0, parts.length - 1).join(' › ')
      : 'Top level';
}

IconData _nodeIcon(QuickAddNodeKind kind) => switch (kind) {
  QuickAddNodeKind.place => Icons.place_outlined,
  QuickAddNodeKind.container => Icons.inventory_2_outlined,
};

/// Names worth offering after "in"/"to": what is right here first, then
/// recently touched containers, then places.
List<String> _relevantNames(
  QuickAddScope scope,
  List<Location> locations,
  List<graph.Container> containers,
) {
  final names = <String>[];
  if (scope.containerId != null) {
    names.addAll(
      containers
          .where((c) => c.parentContainerId == scope.containerId)
          .map((c) => c.name),
    );
  }
  if (scope.locationId != null) {
    names
      ..addAll(
        containers
            .where(
              (c) =>
                  c.locationId == scope.locationId &&
                  c.parentContainerId == null,
            )
            .map((c) => c.name),
      )
      ..addAll(
        locations
            .where((l) => l.parentLocationId == scope.locationId)
            .map((l) => l.name),
      );
  }
  final recent = [...containers]
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  names
    ..addAll(recent.map((c) => c.name))
    ..addAll(locations.map((l) => l.name));
  return names;
}

class _HelpPanel extends StatelessWidget {
  const _HelpPanel();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodySmall;
    final strong = style?.copyWith(
      color: scheme.onSurface,
      fontWeight: FontWeight.w600,
    );

    Widget line(String lead, String rest) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xxs),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: lead, style: strong),
            TextSpan(text: rest),
          ],
        ),
        style: style,
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              line('make a … ', 'creates a container.'),
              line('add my … ', 'creates an item and opens it for details.'),
              line(
                'Lists: ',
                '“add a bracelet, a ring and a pendant” makes three at once.',
              ),
              line(
                'Same kind: ',
                '“add pendants: jasper, onyx and carbuncle” or “jasper, onyx '
                    'and carbuncle pendants” makes Jasper pendant, Onyx pendant…',
              ),
              line(
                'in / to … ',
                'says where. Chain them: “in the shelf in my kitchen”.',
              ),
              line(
                'Missing places ',
                'and containers are created after you confirm. Close '
                    'spellings still match, and if two things share a name '
                    'you pick one.',
              ),
              line(
                'Two with one name? ',
                'You pick, or say it up front: “to the drawer in the garage”.',
              ),
              line(
                'No “in”? ',
                'It goes on the page you opened this from.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live read-back of the sentence: the path, outermost first, then the new
/// thing, with what will be created marked.
class _PlanPreview extends StatelessWidget {
  const _PlanPreview({
    required this.plan,
    required this.onPick,
    required this.recent,
    required this.onWhere,
    required this.onSearchWhere,
    required this.counts,
    required this.onChoose,
  });

  /// Items in each place or container, by [QuickAddNode.key].
  final Map<String, int> counts;
  final void Function(QuickAddStep step, QuickAddNode node) onChoose;

  final QuickAddPlan plan;
  final ValueChanged<QuickAddStep> onPick;

  /// Containers to offer when the sentence doesn't say where.
  final List<QuickAddNode> recent;
  final ValueChanged<QuickAddNode> onWhere;
  final VoidCallback onSearchWhere;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rows = <Widget>[];
    var depth = 0;

    if (plan.needsWhere) {
      rows.add(
        Padding(
          key: const Key('quick_add_where'),
          padding: const EdgeInsets.only(top: 5, bottom: AppSpacing.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.help_outline,
                    size: 18,
                    color: scheme.tertiary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    'Where should ${plan.command.isList ? 'they' : 'it'} go?',
                    style: theme.textTheme.titleSmall,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final node in recent)
                    ActionChip(
                      avatar: Icon(_nodeIcon(node.kind), size: 16),
                      label: Text(node.name),
                      tooltip: node.path,
                      onPressed: () => onWhere(node),
                    ),
                  ActionChip(
                    key: const Key('quick_add_where_search'),
                    avatar: const Icon(Icons.search, size: 16),
                    label: const Text('Search…'),
                    onPressed: onSearchWhere,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      depth = 1;
    }

    if (plan.anchor != null &&
        (plan.steps.isEmpty ||
            plan.steps.first.status == QuickAddStepStatus.create)) {
      rows.add(
        _PreviewRow(
          depth: depth++,
          icon: _nodeIcon(plan.anchor!.kind),
          name: plan.anchor!.name,
          tag: 'Here · change',
          tagTone: _TagTone.quiet,
          onTap: onSearchWhere,
        ),
      );
    }

    for (final step in plan.steps) {
      rows.add(
        switch (step.status) {
          QuickAddStepStatus.existing => _PreviewRow(
            depth: depth,
            icon: _nodeIcon(step.kind),
            name: step.name,
            tag: 'Found',
            tagTone: _TagTone.quiet,
          ),
          QuickAddStepStatus.create => _PreviewRow(
            depth: depth,
            icon: _nodeIcon(step.kind),
            name: step.name,
            tag: step.kind == QuickAddNodeKind.place
                ? 'New place'
                : 'New container',
            tagTone: _TagTone.create,
          ),
          QuickAddStepStatus.choose => Padding(
            key: const Key('quick_add_choose'),
            padding: EdgeInsets.only(
              left: (depth * 14).toDouble().clamp(0, 70),
              top: 5,
              bottom: AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.call_split, size: 18, color: scheme.tertiary),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'You have ${step.candidates.length} '
                        '${_plural(step.name.toLowerCase())}. Which one?',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final node in step.candidates)
                      ActionChip(
                        avatar: Icon(_nodeIcon(node.kind), size: 16),
                        label: Text(
                          _withCount(_parentPath(node), counts[node.key]),
                        ),
                        tooltip: node.path,
                        onPressed: () => onChoose(step, node),
                      ),
                  ],
                ),
              ],
            ),
          ),
          QuickAddStepStatus.pending => _PreviewRow(
            depth: depth,
            icon: _nodeIcon(step.kind),
            name: step.name,
            tag: 'After you pick',
            tagTone: _TagTone.quiet,
          ),
        },
      );
      depth++;
    }

    final command = plan.command;
    final existing = plan.existingSubject;
    final kindIcon = switch (command.kind) {
      QuickAddKind.item => Icons.sell_outlined,
      QuickAddKind.container => Icons.inventory_2_outlined,
      QuickAddKind.place => Icons.place_outlined,
    };
    final kindTag = switch (command.kind) {
      QuickAddKind.item => 'New item',
      QuickAddKind.container => 'New container',
      QuickAddKind.place => 'New place',
    };
    for (final entry in command.entries) {
      rows.add(
        _PreviewRow(
          depth: depth,
          icon: kindIcon,
          name: entry.quantity > 1
              ? '${entry.name} ×${entry.quantity}'
              : entry.name,
          tag: existing != null ? 'Already here' : kindTag,
          tagTone: existing != null ? _TagTone.quiet : _TagTone.create,
          emphasized: true,
        ),
      );
    }

    return DecoratedBox(
      key: const Key('quick_add_preview'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(AppRadius.lg - 2),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        ),
      ),
    );
  }
}

enum _TagTone { quiet, create, choose }

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({
    required this.depth,
    required this.icon,
    required this.name,
    required this.tag,
    required this.tagTone,
    this.emphasized = false,
    this.onTap,
  });

  final int depth;
  final IconData icon;
  final String name;
  final String tag;
  final _TagTone tagTone;
  final bool emphasized;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (tagBg, tagFg) = switch (tagTone) {
      _TagTone.quiet => (
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      _TagTone.create => (scheme.primaryContainer, scheme.onPrimaryContainer),
      _TagTone.choose => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
    };

    final row = Padding(
      padding: EdgeInsets.only(
        left: (depth * 14).toDouble().clamp(0, 70),
        top: 5,
        bottom: 5,
      ),
      child: Row(
        children: [
          if (depth > 0) ...[
            Icon(
              Icons.subdirectory_arrow_right,
              size: 14,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(width: 2),
          ],
          Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  (emphasized
                          ? theme.textTheme.titleSmall
                          : theme.textTheme.bodyMedium)
                      ?.copyWith(
                        fontWeight: emphasized ? FontWeight.w700 : null,
                      ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          DecoratedBox(
            decoration: BoxDecoration(
              color: tagBg,
              borderRadius: BorderRadius.circular(AppRadius.xl),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Text(
                tag,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: tagFg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) {
      return row;
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: row,
    );
  }
}

/// A chunky tappable word tile that sinks when pressed, for building the
/// sentence by tapping.
class WordTile extends StatefulWidget {
  const WordTile({
    required this.label,
    required this.tone,
    required this.onTap,
    super.key,
  });

  final String label;
  final QuickAddChipTone tone;
  final VoidCallback onTap;

  @override
  State<WordTile> createState() => _WordTileState();
}

class _WordTileState extends State<WordTile> {
  var _down = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (fill, ink) = switch (widget.tone) {
      QuickAddChipTone.verb => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      QuickAddChipTone.link => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      QuickAddChipTone.noun => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      QuickAddChipTone.name => (scheme.surfaceContainerLow, scheme.onSurface),
    };
    const lift = 3.0;

    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 70),
          margin: EdgeInsets.only(
            top: _down ? lift : 0,
            bottom: _down ? 0 : lift,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(color: scheme.outline, width: 1.5),
            boxShadow: [
              if (!_down)
                BoxShadow(
                  color: scheme.outline,
                  offset: const Offset(0, lift),
                ),
            ],
          ),
          child: Text(
            widget.label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
