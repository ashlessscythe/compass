import 'dart:async';

import 'package:compass/features/voice/application/voice_prefs.dart';
import 'package:compass/features/voice/application/voice_voices.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/widgets/compass_scaffold.dart';
import 'package:compass/widgets/section_header.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How to get a better voice, per platform.
String betterVoicesHowTo({required bool hasGoodVoice}) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return 'More voices come from your phone’s text-to-speech engine: '
        'Settings › System › Languages › Text-to-speech output.';
  }
  final intro = hasGoodVoice
      ? 'More voices are free in iOS Settings'
      : 'This iPhone only has the small built-in voices. Better ones are '
            'free in iOS Settings';
  return '$intro: General › Read & Speak › Voices › English (on iOS 18, '
      'Accessibility › Spoken Content › Voices). Pick one marked Enhanced '
      'or Premium, such as Ava, Zoe or Evan, and download it. Come back '
      'here and it shows up. Voices run on the phone.';
}

/// Settings › Voice › Voice: which installed voice speaks replies.
class VoicePickerPage extends HookConsumerWidget {
  const VoicePickerPage({super.key});

  static const _sample = 'Got it. The black case has seven pieces.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voices = ref.watch(systemVoicesProvider);
    final chosenId = ref.watch(voiceVoiceIdProvider);
    final rate = ref.watch(voiceStyleProvider).speechRate;
    final tts = useMemoized(FlutterTts.new);
    useEffect(
      () =>
          () => unawaited(tts.stop()),
      [tts],
    );
    // A voice downloaded in iOS Settings shows up on return.
    useOnAppLifecycleStateChange((_, state) {
      if (state == AppLifecycleState.resumed) {
        ref.invalidate(systemVoicesProvider);
      }
    });

    Future<void> preview(SystemVoice? voice) async {
      await tts.stop();
      await tts.setSpeechRate(rate);
      if (voice != null) {
        await tts.setVoice(voice.toTts());
      } else {
        final list = voices.valueOrNull ?? const <SystemVoice>[];
        final best = pickVoice(list, deviceLocaleTag());
        if (best != null) {
          await tts.setVoice(best.toTts());
        } else {
          await tts.clearVoice();
        }
      }
      await tts.speak(_sample);
    }

    Future<void> choose(SystemVoice? voice) async {
      await ref.read(voiceVoiceIdProvider.notifier).setVoiceId(voice?.id);
      await preview(voice);
    }

    return CompassScaffold(
      title: 'Voice',
      body: voices.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text('Couldn’t list voices.')),
        data: (list) {
          final best = pickVoice(list, deviceLocaleTag());
          final chosen = list.where((v) => v.id == chosenId).firstOrNull;
          final hasGood = list.any(
            (v) => v.quality != SystemVoiceQuality.standard,
          );
          return ListView(
            children: [
              if (!hasGood) ...[
                Card(
                  key: const Key('voice_get_better'),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.download_outlined),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Text(betterVoicesHowTo(hasGoodVoice: false)),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              GroupedSection(
                title: 'Speaks replies',
                children: [
                  _VoiceTile(
                    key: const Key('voice_auto'),
                    title: 'Best installed',
                    subtitle: best == null
                        ? 'The phone’s default voice'
                        : '${best.name} (${best.quality.label})',
                    selected: chosen == null,
                    onTap: () => choose(null),
                    onPreview: () => preview(null),
                  ),
                ],
              ),
              for (final quality in SystemVoiceQuality.values.reversed)
                if (list.any((v) => v.quality == quality))
                  GroupedSection(
                    title: quality.label,
                    children: [
                      for (final voice in list.where(
                        (v) => v.quality == quality,
                      ))
                        _VoiceTile(
                          key: Key('voice_${voice.id}'),
                          title: voice.name,
                          subtitle: voice.locale,
                          selected: chosen == voice,
                          onTap: () => choose(voice),
                          onPreview: () => preview(voice),
                        ),
                    ],
                  ),
              if (hasGood)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(
                    betterVoicesHowTo(hasGoodVoice: true),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _VoiceTile extends StatelessWidget {
  const _VoiceTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    required this.onPreview,
    super.key,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(
        selected ? Icons.check_circle : Icons.circle_outlined,
        color: selected ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: IconButton(
        tooltip: 'Play a sample',
        icon: const Icon(Icons.play_circle_outline),
        onPressed: onPreview,
      ),
      onTap: onTap,
    );
  }
}
