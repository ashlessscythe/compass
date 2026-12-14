import 'dart:async';

import 'package:compass/features/assist/application/assist_backends.dart';
import 'package:compass/features/assist/application/assist_providers.dart';
import 'package:compass/features/voice/application/cloud_speaker.dart';
import 'package:compass/features/voice/application/voice_prefs.dart';
import 'package:compass/features/voice/application/voice_voices.dart';
import 'package:compass/features/voice/domain/cloud_voices.dart';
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

/// What the cloud voice allowance comes to, for the picker.
String cloudVoiceAllowance({int? remaining}) {
  String replies(int chars) =>
      'about ${(chars / cloudSpeechCharsPerReply).round()} replies';
  final left = remaining == null ? '' : ' $remaining characters left today.';
  return 'Free: ${replies(cloudSpeechFreeCharsPerDay)} a day. Pro: '
      '${replies(cloudSpeechProCharsPerDay)}. Short replies like “Of what?” '
      'are kept on the phone and don’t count again.$left';
}

/// Settings › Voice › Voice: which voice speaks replies, a cloud voice or
/// one installed on the phone.
class VoicePickerPage extends HookConsumerWidget {
  const VoicePickerPage({super.key});

  static const _sample = 'Got it. The black case has seven pieces.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voices = ref.watch(systemVoicesProvider);
    final chosenId = ref.watch(voiceVoiceIdProvider);
    final cloudId = ref.watch(voiceCloudVoiceProvider);
    final onDeviceOnly = ref.watch(voiceOnDeviceOnlyProvider);
    final cloudAllowed = !kIsWeb && !onDeviceOnly;
    final cloudChosen = cloudAllowed ? cloudVoiceById(cloudId) : null;
    final rate = ref.watch(voiceStyleProvider).speechRate;
    final tts = useMemoized(FlutterTts.new);
    final cloudPreviews = useMemoized(() => <String, CloudSpeaker>{});
    final allowance = useMemoized(
      () => cloudAllowed
          ? ref
                .read(cloudAssistProvider)
                .refreshQuota()
                .then(
                  (_) => ref.read(cloudAssistProvider).speechQuota,
                )
          : Future<AssistQuota?>.value(),
      [cloudAllowed],
    );
    final speechQuota = useFuture(allowance).data;
    useEffect(
      () => () {
        unawaited(tts.stop());
        for (final speaker in cloudPreviews.values) {
          unawaited(speaker.dispose());
        }
      },
      [tts],
    );
    // A voice downloaded in iOS Settings shows up on return.
    useOnAppLifecycleStateChange((_, state) {
      if (state == AppLifecycleState.resumed) {
        ref.invalidate(systemVoicesProvider);
      }
    });

    Future<void> stopPreviews() async {
      await tts.stop();
      for (final speaker in cloudPreviews.values) {
        await speaker.stop();
      }
    }

    Future<void> previewCloud(CloudVoice voice) async {
      await stopPreviews();
      final speaker = cloudPreviews.putIfAbsent(
        voice.id,
        () => ref.read(cloudSpeakerFactoryProvider)(voice.id),
      );
      if (await speaker.speak(_sample)) {
        return;
      }
      if (!context.mounted) {
        return;
      }
      final reason = speaker.lastFallback ?? '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            reason == 'limited_daily_quota'
                ? 'Today’s cloud voice allowance is used up. Your phone’s '
                      'voice speaks until it resets.'
                : reason.startsWith('limited')
                ? 'The cloud voices are busy. Try again in a minute.'
                : 'Couldn’t reach the cloud voices. Check your connection.',
          ),
        ),
      );
    }

    Future<void> chooseCloud(CloudVoice voice) async {
      await ref.read(voiceCloudVoiceProvider.notifier).setCloudVoice(voice.id);
      await previewCloud(voice);
    }

    Future<void> preview(SystemVoice? voice) async {
      await stopPreviews();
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
      await ref.read(voiceCloudVoiceProvider.notifier).setCloudVoice(null);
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
              if (!kIsWeb)
                GroupedSection(
                  key: const Key('voice_cloud_section'),
                  title: 'Cloud voices',
                  footer: cloudAllowed
                      ? 'Natural voices from Deepgram, run on Cloudflare. '
                            'Compass sends the text of each reply, never your '
                            'audio. Your phone’s voice below speaks instead '
                            'when you’re offline, the service is slow, or '
                            'today’s allowance is used up. '
                            '${cloudVoiceAllowance(
                              remaining: speechQuota?.remaining,
                            )}'
                      : 'Cloud voices are off while “Keep voice on this '
                            'phone” is on in Settings › Voice, so replies '
                            'stay on the phone. Turn it off to use them.',
                  children: [
                    for (final voice in cloudVoices)
                      _VoiceTile(
                        key: Key('voice_cloud_${voice.id}'),
                        title: voice.name,
                        subtitle: voice.description,
                        selected: cloudChosen == voice,
                        enabled: cloudAllowed,
                        onTap: () => chooseCloud(voice),
                        onPreview: () => previewCloud(voice),
                      ),
                  ],
                ),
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
                title: 'On this phone',
                footer: cloudChosen == null
                    ? null
                    : 'Speaks when ${cloudChosen.name} can’t.',
                children: [
                  _VoiceTile(
                    key: const Key('voice_auto'),
                    title: 'Best installed',
                    subtitle: best == null
                        ? 'The phone’s default voice'
                        : '${best.name} (${best.quality.label})',
                    selected: cloudChosen == null && chosen == null,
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
                          selected: cloudChosen == null && chosen == voice,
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
    this.enabled = true,
    super.key,
  });

  final bool enabled;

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
        onPressed: enabled ? onPreview : null,
      ),
      enabled: enabled,
      onTap: onTap,
    );
  }
}
