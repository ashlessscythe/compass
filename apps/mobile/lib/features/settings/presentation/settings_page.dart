import 'dart:async';

import 'package:compass/core/constants/sync_build_config.dart';
import 'package:compass/features/assist/presentation/assist_settings_section.dart';
import 'package:compass/features/entitlements/application/entitlement_providers.dart';
import 'package:compass/features/entitlements/domain/compass_feature.dart';
import 'package:compass/features/entitlements/presentation/unlock_sheet.dart';
import 'package:compass/features/sync/application/sync_providers.dart';
import 'package:compass/features/voice/application/apple_speech_analyzer.dart';
import 'package:compass/features/voice/application/voice_prefs.dart';
import 'package:compass/features/voice/application/voice_voices.dart';
import 'package:compass/features/voice/domain/cloud_voices.dart';
import 'package:compass/features/voice/domain/voice_style.dart';
import 'package:compass/routing/routes.dart';
import 'package:compass/theme/app_spacing.dart';
import 'package:compass/widgets/compass_scaffold.dart';
import 'package:compass/widgets/section_header.dart';
import 'package:compass/widgets/confirm_delete.dart';
import 'package:compass/widgets/name_prompt.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Settings surface: themes, domain packs, and sync.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canSync = ref.watch(canUseFeatureProvider(CompassFeature.cloudSync));
    final syncSession = ref.watch(syncSessionProvider);

    return CompassScaffold(
      title: 'Settings',
      body: ListView(
        children: [
          GroupedSection(
            title: 'Appearance',
            children: [
              ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('Themes'),
                subtitle: const Text('Dark, Light, Gray — and ambience skins'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(AppRoutes.themes),
              ),
            ],
          ),
          GroupedSection(
            title: 'Domain packs',
            children: [
              ListTile(
                leading: const Icon(Icons.category_outlined),
                title: const Text('Domain packs'),
                subtitle: const Text(
                  'Install or update verticals from getcompass.space',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(AppRoutes.domainPacks),
              ),
            ],
          ),
          GroupedSection(
            title: 'Voice',
            footer: ref.watch(voiceOnDeviceOnlyProvider)
                ? 'Speech is recognised on this phone only, and smart '
                      'understanding uses only Apple Intelligence on this '
                      'phone. Phones without an on-device speech model for '
                      'their language, and Android, type instead.'
                : 'Your phone’s speech service may send your audio to Apple '
                      '(or Google on Android) to turn it into text. When the '
                      'rules can’t follow a sentence and this phone has no '
                      'Apple Intelligence, the sentence and the names of your '
                      'places and things go to Compass’s cloud model. With a '
                      'cloud voice picked, the text of each reply goes to '
                      'Compass’s voice service.',
            children: [
              SwitchListTile(
                key: const Key('voice_on_device_only'),
                secondary: const Icon(Icons.mic_none),
                title: const Text('Keep voice on this phone'),
                subtitle: const Text(
                  'Speech and smart understanding stay on this phone',
                ),
                value: ref.watch(voiceOnDeviceOnlyProvider),
                onChanged: (value) => ref
                    .read(voiceOnDeviceOnlyProvider.notifier)
                    .setOnDeviceOnly(value),
              ),
              ListTile(
                key: const Key('voice_style'),
                leading: const Icon(Icons.record_voice_over_outlined),
                title: const Text('Speaking style'),
                subtitle: Text(ref.watch(voiceStyleProvider).blurb),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.md,
                ),
                child: SegmentedButton<VoiceStyle>(
                  key: const Key('voice_style_picker'),
                  showSelectedIcon: false,
                  segments: [
                    for (final style in VoiceStyle.values)
                      ButtonSegment(
                        value: style,
                        label: Text(style.label),
                      ),
                  ],
                  selected: {ref.watch(voiceStyleProvider)},
                  onSelectionChanged: (picked) => ref
                      .read(voiceStyleProvider.notifier)
                      .setStyle(picked.single),
                ),
              ),
              ListTile(
                key: const Key('voice_picker'),
                leading: const Icon(Icons.graphic_eq),
                title: const Text('Voice'),
                subtitle: Text(_voiceSummary(ref)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(AppRoutes.voicePicker),
              ),
              if (ref.watch(speechAnalyzerAvailableProvider).valueOrNull ??
                  false)
                SwitchListTile(
                  key: const Key('voice_newer_engine'),
                  secondary: const Icon(Icons.auto_awesome_outlined),
                  title: const Text('Newer speech engine'),
                  subtitle: const Text(
                    'iOS 26’s on-device model. Often better with long '
                    'sentences, but it can’t be taught your place and item '
                    'names the way the standard one is.',
                  ),
                  value: ref.watch(voiceNewerEngineProvider),
                  onChanged: (value) => ref
                      .read(voiceNewerEngineProvider.notifier)
                      .setNewerEngine(value),
                ),
            ],
          ),
          const AssistSettingsSection(),
          GroupedSection(
            title: 'Sync',
            footer: isDevSyncBuild
                ? 'Dev-sync test build: Sync unlocked via dev secret. '
                      'Do not submit this build for App Review.'
                : null,
            children: _syncTiles(
              context,
              ref,
              canSync: canSync,
              syncSession: syncSession,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }

  /// "Ava (Premium)", or what "Best installed" resolves to.
  String _voiceSummary(WidgetRef ref) {
    final cloud = cloudVoiceById(ref.watch(voiceCloudVoiceProvider));
    final phone = _phoneVoiceSummary(ref);
    if (cloud == null || kIsWeb) {
      return phone;
    }
    if (ref.watch(voiceOnDeviceOnlyProvider)) {
      return '$phone. ${cloud.name} (cloud) is off while voice stays on '
          'this phone.';
    }
    return '${cloud.name} (cloud voice)';
  }

  String _phoneVoiceSummary(WidgetRef ref) {
    final voices = ref.watch(systemVoicesProvider).valueOrNull;
    if (voices == null) {
      return 'Best installed';
    }
    final chosenId = ref.watch(voiceVoiceIdProvider);
    final voice = pickVoice(voices, deviceLocaleTag(), chosenId: chosenId);
    if (voice == null) {
      return 'Phone default. Tap to get a better voice.';
    }
    final label = '${voice.name} (${voice.quality.label})';
    return voices.any((v) => v.id == chosenId)
        ? label
        : 'Best installed: $label';
  }

  List<Widget> _syncTiles(
    BuildContext context,
    WidgetRef ref, {
    required bool canSync,
    required AsyncValue<SyncSessionSnapshot> syncSession,
  }) {
    if (!canSync) {
      // An account made while subscribed must stay deletable after the
      // subscription lapses (App Review 5.1.1(v)).
      final signedIn = syncSession.valueOrNull?.signedIn ?? false;
      return [
        ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: const Text('Compass Sync'),
          subtitle: const Text(
            'Backup and multi-device sync — requires Sync',
          ),
          trailing: const Icon(Icons.lock_outline),
          onTap: () => showSyncUnlockSheet(context, ref),
        ),
        if (signedIn) _deleteAccountTile(context, ref),
      ];
    }

    return syncSession.when(
      data: (session) {
        final tiles = <Widget>[
          ListTile(
            leading: Icon(
              session.signedIn
                  ? Icons.cloud_done_outlined
                  : Icons.cloud_outlined,
            ),
            title: Text(session.signedIn ? 'Signed in' : 'Not signed in'),
            subtitle: Text(
              session.lastSuccessAt == null
                  ? (session.apiConfigured
                        ? 'Sign in to push and pull your graph'
                        : 'Set COMPASS_API_BASE_URL to enable sync')
                  : 'Last synced ${session.lastSuccessAt!.toLocal()}',
            ),
          ),
        ];

        if (!session.signedIn) {
          tiles.add(
            ListTile(
              leading: const Icon(Icons.apple),
              title: const Text('Sign in with Apple'),
              enabled: session.apiConfigured,
              onTap: session.apiConfigured
                  ? () => _signInApple(context, ref)
                  : null,
            ),
          );
          final auth = ref.read(syncAuthControllerProvider);
          if (auth.canUseDevAuth) {
            tiles.add(
              ListTile(
                leading: const Icon(Icons.bug_report_outlined),
                title: const Text('Dev sign-in'),
                subtitle: Text(
                  kDebugMode ? 'Simulator / local API' : 'Test build dev auth',
                ),
                onTap: () => _signInDev(context, ref),
              ),
            );
          }
        } else {
          tiles.addAll([
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('Sync now'),
              onTap: () => _syncNow(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out of Sync'),
              onTap: () => _signOut(context, ref),
            ),
            _deleteAccountTile(context, ref),
          ]);
        }
        return tiles;
      },
      loading: () => [
        const ListTile(
          title: Text('Checking sync…'),
        ),
      ],
      error: (error, _) => [
        ListTile(
          title: Text('Sync status unavailable: $error'),
        ),
      ],
    );
  }

  Widget _deleteAccountTile(BuildContext context, WidgetRef ref) {
    final error = Theme.of(context).colorScheme.error;
    return ListTile(
      leading: Icon(Icons.delete_forever_outlined, color: error),
      title: Text('Delete Sync account', style: TextStyle(color: error)),
      subtitle: const Text(
        'Removes your account and synced data from our servers',
      ),
      onTap: () => _deleteAccount(context, ref),
    );
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmDelete(
      context,
      title: 'Delete Sync account?',
      body:
          'This permanently deletes your Compass Sync account and the '
          'inventory stored with it on our servers. Other devices will stop '
          'syncing. The inventory on this device stays.\n\n'
          'This does not cancel your subscription. Manage it in your App '
          'Store account settings.',
      confirmLabel: 'Delete account',
    );
    if (!confirmed || !context.mounted) {
      return;
    }
    final error = await ref.read(syncAuthControllerProvider).deleteAccount();
    if (!context.mounted) {
      return;
    }
    if (error != null) {
      showFailureSnackBar(context, error);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sync account deleted')),
      );
    }
  }

  Future<void> _signInApple(BuildContext context, WidgetRef ref) async {
    final error = await ref.read(syncAuthControllerProvider).signInWithApple();
    if (!context.mounted) {
      return;
    }
    if (error != null) {
      showFailureSnackBar(context, error);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Signed in for Sync')),
      );
    }
  }

  Future<void> _signInDev(BuildContext context, WidgetRef ref) async {
    final error = await ref.read(syncAuthControllerProvider).signInDev();
    if (!context.mounted) {
      return;
    }
    if (error != null) {
      showFailureSnackBar(context, error);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dev sync session ready')),
      );
    }
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    await ref.read(syncAuthControllerProvider).signOut();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Signed out of Sync')),
      );
    }
  }

  Future<void> _syncNow(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(content: Text('Syncing…')),
    );
    final result = await ref.read(syncAuthControllerProvider).syncNow();
    if (!context.mounted) {
      return;
    }
    if (!result.ok) {
      showFailureSnackBar(context, result.errorMessage ?? 'Sync failed');
      return;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Synced — pushed ${result.pushed}, pulled ${result.pulled}',
        ),
      ),
    );
  }
}
