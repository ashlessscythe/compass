import 'dart:async';
import 'dart:math' as math;

import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/container.dart' as graph;
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/core/utils/result.dart';
import 'package:compass/features/assist/application/assist_providers.dart';
import 'package:compass/features/assets/application/asset_service.dart';
import 'package:compass/features/containers/application/container_service.dart';
import 'package:compass/features/domains/application/domain_pack_registry.dart';
import 'package:compass/features/domains/application/module_scope.dart';
import 'package:compass/features/locations/application/location_service.dart';
import 'package:compass/features/quick_add/application/quick_add_service.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';
import 'package:compass/features/quick_add/presentation/quick_add_sheet.dart';
import 'package:compass/features/voice/application/voice_io.dart';
import 'package:compass/features/voice/application/voice_prefs.dart';
import 'package:compass/features/voice/application/voice_session.dart';
import 'package:compass/features/voice/domain/voice_assistant.dart';
import 'package:compass/features/voice/domain/voice_world.dart';
import 'package:compass/routing/routes.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/widgets/graph_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const voiceModeButtonKey = Key('voice_mode_button');
const voiceModePageKey = Key('voice_mode_page');
const voiceTypeFieldKey = Key('voice_type_field');
const voiceMicKey = Key('voice_mic');
const voiceListenAgainKey = Key('voice_listen_again');

/// Opens voice mode from a page, then lands on wherever the conversation
/// ended up ("go to the bedroom"), if that's somewhere else.
///
/// With [editAssetId] (the mic on an item's page) it starts straight away
/// on that item's details, and stays on the item's page afterwards.
Future<void> openVoiceMode(
  BuildContext context, {
  QuickAddScope scope = const QuickAddScope.home(),
  String? editAssetId,
}) async {
  final end = await Navigator.of(context).push<QuickAddNode?>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => VoiceModePage(scope: scope, editAssetId: editAssetId),
    ),
  );
  if (end == null || editAssetId != null || !context.mounted) {
    return;
  }
  final here = end.id == scope.containerId || end.id == scope.locationId;
  if (here) {
    return;
  }
  await context.push(
    end.kind == QuickAddNodeKind.container
        ? AppRoutes.containerPath(end.id)
        : AppRoutes.locationPath(end.id),
  );
}

/// Hands-free assistant: speaks and captions each turn, listens again, and
/// adds, finds and describes things by voice.
class VoiceModePage extends HookConsumerWidget {
  const VoiceModePage({required this.scope, this.editAssetId, super.key});

  final QuickAddScope scope;

  /// Start by filling in this item's details.
  final String? editAssetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    // Keep the lists live while the page is open.
    ref
      ..watch(locationsListProvider)
      ..watch(containersListProvider)
      ..watch(assetsListProvider);
    final moduleId = ref.watch(activeModuleIdProvider);

    VoiceWorld readWorld() {
      final pack = moduleId == null
          ? null
          : ref
                .read(domainPackRegistryProvider)
                .valueOrNull
                ?.packForModule(moduleId);
      final assets =
          ref.read(assetsListProvider).valueOrNull ?? const <Asset>[];
      return VoiceWorld(
        locations:
            ref.read(locationsListProvider).valueOrNull ?? const <Location>[],
        containers:
            ref.read(containersListProvider).valueOrNull ??
            const <graph.Container>[],
        assets: filterAssetsForModule(
          assets,
          pack,
          activeModuleId: moduleId,
        ),
        pack: pack,
      );
    }

    final io = ref.watch(voiceIOProvider);
    final session = useMemoized(() {
      final world = readWorld();
      final startFocus = scope.containerId != null
          ? world.nodeFor(QuickAddNodeKind.container, scope.containerId!)
          : scope.locationId != null
          ? world.nodeFor(QuickAddNodeKind.place, scope.locationId!)
          : null;
      late final VoiceSession s;
      final editing = editAssetId == null
          ? null
          : world.assets.where((a) => a.id == editAssetId).firstOrNull;
      final assistant = VoiceAssistant(
        world: readWorld,
        focus: startFocus,
        editing: editing,
        style: ref.read(voiceStyleProvider),
        fallback: ref.read(assistServiceProvider),
        update: (id, change) =>
            ref.read(assetServiceProvider).editAsset(id: id, change: change),
        add: (plan) async {
          final pack = readWorld().pack;
          final result = await ref
              .read(quickAddServiceProvider)
              .run(
                plan,
                moduleId: moduleId,
                assetTypeId: pack?.defaultAssetTypeId,
              );
          final outcome = result.valueOrNull;
          if (outcome != null) {
            matchNewItemsInBackground(ref, outcome, pack);
          }
          return result;
        },
      );
      s = VoiceSession(
        assistant: assistant,
        io: io,
        onEnd: () {
          if (context.mounted) {
            Navigator.of(context).pop(s.assistant.focus);
          }
        },
      );
      return s;
    }, [io]);
    useEffect(() {
      unawaited(session.start());
      return session.dispose;
    }, [session]);
    useListenable(session);

    final scroll = useScrollController();
    final typing = useState(false);
    final typed = useTextEditingController();
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) {
          unawaited(
            scroll.animateTo(
              scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
            ),
          );
        }
      });
      return null;
    }, [session.lines.length, session.partial]);

    final focus = readWorld().refresh(session.assistant.focus);
    final showTyping = typing.value || session.phase == VoicePhase.typing;

    void sendTyped() {
      final text = typed.text;
      typed.clear();
      unawaited(session.handle(text));
    }

    return Scaffold(
      key: voiceModePageKey,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xs,
                AppSpacing.xs,
                AppSpacing.md,
                0,
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () =>
                        Navigator.of(context).pop(session.assistant.focus),
                    icon: const Icon(Icons.close),
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Voice', style: theme.textTheme.titleMedium),
                        Row(
                          children: [
                            Icon(
                              focus == null
                                  ? Icons.apps_outlined
                                  : focus.kind == QuickAddNodeKind.container
                                  ? Icons.inventory_2_outlined
                                  : Icons.place_outlined,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: AppSpacing.xxs),
                            Flexible(
                              child: Text(
                                focus?.path.replaceAll(' / ', ' › ') ??
                                    'Everything',
                                key: const Key('voice_focus'),
                                style: theme.textTheme.bodySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (session.speechAvailable)
                    Tooltip(
                      message: session.handsFree
                          ? 'Hands-free: listens again after each reply'
                          : 'Tap to talk: tap the mic for each turn',
                      child: FilterChip(
                        key: const Key('voice_hands_free'),
                        label: const Text('Hands-free'),
                        selected: session.handsFree,
                        onSelected: session.setHandsFree,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              // Captions fade out under the header as they scroll up.
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xFF000000)],
                  stops: [0, 0.06],
                ).createShader(rect),
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.md,
                  ),
                  children: [
                    for (final line in session.lines) _Caption(line: line),
                    if (session.partial.isNotEmpty)
                      _Caption(
                        line: VoiceLine(VoiceSpeaker.you, session.partial),
                        live: true,
                      ),
                  ],
                ),
              ),
            ),
            _MicDock(
              session: session,
              onType: () => typing.value = !typing.value,
              typing: showTyping,
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              child: showTyping
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        0,
                        AppSpacing.lg,
                        AppSpacing.md,
                      ),
                      child: TextField(
                        key: voiceTypeFieldKey,
                        controller: typed,
                        autofocus: session.phase == VoicePhase.typing,
                        textInputAction: TextInputAction.send,
                        decoration: InputDecoration(
                          hintText: 'Type what you’d say',
                          prefixIcon: const Icon(Icons.keyboard_outlined),
                          suffixIcon: IconButton(
                            tooltip: 'Send',
                            onPressed: sendTyped,
                            icon: const Icon(Icons.arrow_upward),
                          ),
                        ),
                        onSubmitted: (_) => sendTyped(),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({required this.line, this.live = false});

  final VoiceLine line;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mine = line.speaker == VoiceSpeaker.you;
    final faded = line.ignored || live;

    final bubble = DecoratedBox(
      decoration: BoxDecoration(
        color: mine
            ? scheme.surfaceContainerHighest.withValues(
                alpha: faded ? 0.5 : 1,
              )
            : scheme.primaryContainer,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(AppRadius.lg),
          topRight: const Radius.circular(AppRadius.lg),
          bottomLeft: Radius.circular(mine ? AppRadius.lg : AppRadius.xs),
          bottomRight: Radius.circular(mine ? AppRadius.xs : AppRadius.lg),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md - 2,
          vertical: AppSpacing.sm - 2,
        ),
        child: Text(
          line.text,
          style:
              (mine ? theme.textTheme.bodyLarge : theme.textTheme.titleMedium)
                  ?.copyWith(
                    color: mine
                        ? scheme.onSurface.withValues(alpha: faded ? 0.55 : 1)
                        : scheme.onPrimaryContainer,
                    fontStyle: live ? FontStyle.italic : null,
                    height: 1.3,
                  ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine) ...[
            const IconWell(icon: Icons.graphic_eq, size: 28, iconSize: 16),
            const SizedBox(width: AppSpacing.xs),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: bubble,
                ),
                if (line.ignored)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, right: 4),
                    child: Text(
                      'Not for me, so I let it go',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MicDock extends HookWidget {
  const _MicDock({
    required this.session,
    required this.onType,
    required this.typing,
  });

  final VoiceSession session;
  final VoidCallback onType;
  final bool typing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final phase = session.phase;
    final listening = phase == VoicePhase.listening;
    final calm = MediaQuery.disableAnimationsOf(context);
    final pulse = useAnimationController(
      duration: const Duration(milliseconds: 1400),
    );
    useEffect(() {
      if (listening && !calm) {
        unawaited(pulse.repeat());
      } else {
        pulse
          ..stop()
          ..value = 0;
      }
      return null;
    }, [listening, calm]);

    final status = switch (phase) {
      VoicePhase.starting => 'Getting ready…',
      VoicePhase.listening => 'Listening…',
      VoicePhase.thinking => 'Thinking…',
      VoicePhase.speaking => 'Speaking… tap to interrupt',
      VoicePhase.paused => 'Not listening. Tap the mic to talk',
      VoicePhase.typing => 'Speech is off, so type instead',
    };
    final reason = phase == VoicePhase.typing
        ? session.io.unavailableReason
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 48,
                child: IconButton(
                  tooltip: typing ? 'Hide keyboard' : 'Type instead',
                  isSelected: typing,
                  onPressed: onType,
                  icon: const Icon(Icons.keyboard_outlined),
                  selectedIcon: const Icon(Icons.keyboard_hide_outlined),
                ),
              ),
              Expanded(
                child: Center(
                  child: SizedBox.square(
                    dimension: 112,
                    child: AnimatedBuilder(
                      animation: pulse,
                      builder: (context, child) {
                        final t = pulse.value;
                        return CustomPaint(
                          painter: _PulsePainter(
                            progress: t,
                            color: scheme.primary,
                            active: listening,
                          ),
                          child: child,
                        );
                      },
                      child: Center(
                        child: SizedBox.square(
                          dimension: 76,
                          child: FilledButton(
                            key: voiceMicKey,
                            style: FilledButton.styleFrom(
                              shape: const CircleBorder(),
                              padding: EdgeInsets.zero,
                              backgroundColor: listening
                                  ? scheme.primary
                                  : scheme.primaryContainer,
                              foregroundColor: listening
                                  ? scheme.onPrimary
                                  : scheme.onPrimaryContainer,
                            ),
                            onPressed: session.speechAvailable
                                ? session.toggleMic
                                : null,
                            child: Icon(
                              switch (phase) {
                                VoicePhase.listening => Icons.mic,
                                VoicePhase.speaking => Icons.graphic_eq,
                                VoicePhase.thinking => Icons.more_horiz,
                                VoicePhase.typing => Icons.mic_off_outlined,
                                _ => Icons.mic_none,
                              },
                              size: 32,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            status,
            key: const Key('voice_status'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (phase == VoicePhase.paused)
            TextButton.icon(
              key: voiceListenAgainKey,
              onPressed: session.listenAgain,
              icon: const Icon(Icons.refresh),
              label: const Text('Listen again'),
            ),
          if (reason != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              reason,
              key: const Key('voice_unavailable_reason'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xxs),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.lock_outline,
                size: 12,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Text(
                session.io.onDeviceOnly
                    ? 'Your voice never leaves this phone'
                    : 'Your phone’s speech service may send audio online',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Soft rings that ripple out from the mic while it listens.
class _PulsePainter extends CustomPainter {
  _PulsePainter({
    required this.progress,
    required this.color,
    required this.active,
  });

  final double progress;
  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    if (!active) {
      return;
    }
    final center = size.center(Offset.zero);
    final maxRadius = size.shortestSide / 2;
    for (var i = 0; i < 2; i++) {
      final t = (progress + i / 2) % 1;
      final radius = 38 + (maxRadius - 38) * t;
      final paint = Paint()
        ..color = color.withValues(alpha: 0.28 * (1 - t))
        ..style = PaintingStyle.fill;
      canvas.drawCircle(center, math.max(radius, 0), paint);
    }
  }

  @override
  bool shouldRepaint(_PulsePainter old) =>
      old.progress != progress || old.active != active || old.color != color;
}
