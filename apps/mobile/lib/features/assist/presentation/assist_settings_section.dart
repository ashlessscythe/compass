import 'package:compass/features/assist/application/assist_backends.dart';
import 'package:compass/features/assist/application/assist_metrics.dart';
import 'package:compass/features/assist/application/assist_providers.dart';
import 'package:compass/features/assist/application/assist_service.dart';
import 'package:compass/widgets/section_header.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter/material.dart';

/// Cloud allowances, as set in workers/assist/src/limits.ts. Shown before
/// the Worker has answered; its own numbers win once it has.
const assistFreePerDay = 25;
const assistProPerDay = 250;

/// Settings › Smart understanding: what this phone can use, the cloud
/// allowance, and the stats switch.
class AssistSettingsSection extends ConsumerWidget {
  const AssistSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(assistEnabledProvider);
    final share = ref.watch(assistShareStatsProvider);
    final status = ref.watch(assistStatusProvider);

    return GroupedSection(
      title: 'Smart understanding',
      footer:
          'Two ways to understand what the rules miss. Apple Intelligence '
          'runs on this phone (iPhone 15 Pro or newer with iOS 26), with no '
          'limit. On other phones and the web, Compass’s cloud model can '
          'help when “Keep voice on this phone” is off: '
          '$assistFreePerDay a day free, $assistProPerDay a day with Pro. '
          'Either way you confirm every change, and nothing is ever deleted '
          'by voice.',
      children: [
        SwitchListTile(
          key: const Key('assist_enabled'),
          secondary: const Icon(Icons.auto_awesome_outlined),
          title: const Text('Smart understanding'),
          subtitle: const Text(
            'When Compass can’t follow what you said or typed, a language '
            'model works it out',
          ),
          value: enabled,
          onChanged: (v) => ref.read(assistEnabledProvider.notifier).set(v),
        ),
        status.when(
          data: (s) =>
              _StatusTile(availability: s.availability, quota: s.quota),
          loading: () => const ListTile(
            leading: Icon(Icons.hourglass_empty),
            title: Text('Checking this phone…'),
          ),
          error: (_, _) => const ListTile(
            leading: Icon(Icons.error_outline),
            title: Text('Couldn’t check smart understanding'),
          ),
        ),
        SwitchListTile(
          key: const Key('assist_share_stats'),
          secondary: const Icon(Icons.insights_outlined),
          title: const Text('Share voice stats'),
          subtitle: const Text(
            'Counts and timings only, every few hours, to tune this. Never '
            'what you say or what you own.',
          ),
          value: share,
          onChanged: (v) => ref.read(assistShareStatsProvider.notifier).set(v),
        ),
        ListTile(
          key: const Key('assist_stats'),
          leading: const Icon(Icons.query_stats),
          title: const Text('Smart understanding stats'),
          subtitle: const Text('What this phone has counted'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () =>
              showAssistStats(context, ref.read(assistMetricsProvider)),
        ),
      ],
    );
  }
}

class _StatusTile extends StatelessWidget {
  const _StatusTile({required this.availability, this.quota});

  final AssistAvailability availability;
  final AssistQuota? quota;

  @override
  Widget build(BuildContext context) {
    final a = availability;
    final (icon, title, subtitle) = switch (a.route) {
      AssistRoute.onDevice => (
        Icons.phone_iphone,
        'Using Apple Intelligence on this phone',
        'Nothing leaves your phone. No daily limit.',
      ),
      AssistRoute.cloud => (
        Icons.cloud_outlined,
        'Using Compass’s cloud model',
        _cloudLine(),
      ),
      AssistRoute.none when !a.enabled => (
        Icons.block,
        'Off',
        'Sentences the rules can’t read are skipped.',
      ),
      AssistRoute.none => (
        Icons.phonelink_lock,
        'Not available while voice stays on this phone',
        '${a.onDevice.explanation}. Turn off “Keep voice on this phone” to '
            'use Compass’s cloud model instead. What you said and the '
            'names of your places and things are then sent to it, only '
            'when the rules miss.',
      ),
    };
    return ListTile(
      key: const Key('assist_status'),
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
    );
  }

  String _cloudLine() {
    final q = quota;
    final because = availability.onDevice.reason == 'unsupported'
        ? ''
        : ' (${availability.onDevice.explanation.toLowerCase()})';
    final sends =
        'Only sentences the rules miss are sent, with the names of your '
        'places and things$because.';
    if (q == null) {
      return 'Free: $assistFreePerDay a day. Pro: $assistProPerDay a day. '
          '$sends';
    }
    final plan = q.pro
        ? 'Pro: ${q.perDay} a day'
        : 'Free: ${q.perDay} a day (Pro: $assistProPerDay)';
    return '$plan, ${q.remaining} left today. $sends';
  }
}

/// The phone's own counts, for Settings.
Future<void> showAssistStats(
  BuildContext context,
  AssistMetrics metrics,
) async {
  final t = await metrics.totals();
  if (!context.mounted) {
    return;
  }
  final c = t.total;
  String avg(String side) {
    final calls = c['$side.calls'];
    return calls == 0 ? '–' : '${c['$side.latencyMsSum'] ~/ calls} ms';
  }

  final turns = c['utterances'];
  final missed = c['rulesMissed'];
  final rows = <(String, String)>[
    ('Voice turns', '$turns'),
    (
      'Rules missed',
      turns == 0 ? '0' : '$missed (${(missed * 100 / turns).round()}%)',
    ),
    ('Skipped as chatter', '${c['gated']}'),
    ('No model available', '${c['unavailable']}'),
    ('On this phone', '${c['onDevice.calls']} calls, ${avg('onDevice')}'),
    ('Cloud', '${c['cloud.calls']} calls, ${avg('cloud')}'),
    ('Cloud limit hit', '${c['cloud.limited']}'),
    ('Understood', '${c['onDevice.commands'] + c['cloud.commands']}'),
    ('Confirmed / declined', '${c['confirmed']} / ${c['declined']}'),
  ];
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Smart understanding stats'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(child: Text(label)),
                  Text(value),
                ],
              ),
            ),
          if (t.since != null) ...[
            const SizedBox(height: 8),
            Text(
              'Since ${MaterialLocalizations.of(context).formatShortDate(t.since!.toLocal())}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await metrics.reset();
            if (context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}
