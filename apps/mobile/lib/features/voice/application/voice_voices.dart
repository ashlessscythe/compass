import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// How natural a system voice sounds. iOS ships small "compact" voices;
/// Enhanced and Premium ones are free downloads in Settings and sound far
/// more human.
enum SystemVoiceQuality {
  standard('Standard'),
  enhanced('Enhanced'),
  premium('Premium');

  const SystemVoiceQuality(this.label);

  final String label;
}

/// One text-to-speech voice installed on the phone.
@immutable
class SystemVoice {
  const SystemVoice({
    required this.id,
    required this.name,
    required this.locale,
    this.quality = SystemVoiceQuality.standard,
  });

  /// iOS's voice identifier; on Android the voice name.
  final String id;
  final String name;

  /// BCP 47 tag, e.g. en-US.
  final String locale;
  final SystemVoiceQuality quality;

  /// What flutter_tts's `setVoice` takes: iOS matches the identifier,
  /// Android the name and locale.
  Map<String, String> toTts() => {
    'identifier': id,
    'name': name,
    'locale': locale,
  };

  @override
  bool operator ==(Object other) => other is SystemVoice && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Reads flutter_tts's `getVoices` answer. Leaves out Apple's novelty and
/// Eloquence voices (Bells, Bubbles, Eddy…), which are robotic or jokes,
/// and on Android any voice that needs the network.
List<SystemVoice> parseSystemVoices(Object? raw) {
  if (raw is! List) {
    return const [];
  }
  final out = <SystemVoice>[];
  for (final entry in raw) {
    if (entry is! Map) {
      continue;
    }
    final name = entry['name']?.toString();
    final locale = entry['locale']?.toString().replaceAll('_', '-');
    if (name == null || name.isEmpty || locale == null || locale.isEmpty) {
      continue;
    }
    final id = entry['identifier']?.toString() ?? name;
    if (id.contains('speech.synthesis.voice') || id.contains('eloquence')) {
      continue;
    }
    if (entry['network_required']?.toString() == '1') {
      continue;
    }
    out.add(
      SystemVoice(
        id: id,
        name: name,
        locale: locale,
        quality: switch (entry['quality']?.toString().toLowerCase()) {
          'premium' || 'very high' => SystemVoiceQuality.premium,
          'enhanced' || 'high' => SystemVoiceQuality.enhanced,
          _ => SystemVoiceQuality.standard,
        },
      ),
    );
  }
  return out;
}

String _language(String tag) => tag.split(RegExp('[-_]')).first.toLowerCase();

/// The voices for [localeTag]'s language, best first: Premium, then
/// Enhanced, then Standard; within each, the phone's own region first
/// (en-US before en-GB), then by name.
List<SystemVoice> voicesFor(List<SystemVoice> voices, String localeTag) {
  final language = _language(localeTag);
  final tag = localeTag.replaceAll('_', '-').toLowerCase();
  final same = voices.where((v) => _language(v.locale) == language).toList()
    ..sort((a, b) {
      final q = b.quality.index.compareTo(a.quality.index);
      if (q != 0) {
        return q;
      }
      final ra = a.locale.toLowerCase() == tag ? 0 : 1;
      final rb = b.locale.toLowerCase() == tag ? 0 : 1;
      if (ra != rb) {
        return ra.compareTo(rb);
      }
      return a.name.compareTo(b.name);
    });
  return same;
}

/// The voice replies use: the one picked in Settings when it's still
/// installed, else the best Enhanced or Premium voice for the phone's
/// language, else null (the system default for the language).
SystemVoice? pickVoice(
  List<SystemVoice> voices,
  String localeTag, {
  String? chosenId,
}) {
  if (chosenId != null) {
    final chosen = voices.firstWhereOrNull((v) => v.id == chosenId);
    if (chosen != null) {
      return chosen;
    }
  }
  final best = voicesFor(voices, localeTag).firstOrNull;
  if (best == null || best.quality == SystemVoiceQuality.standard) {
    return null;
  }
  return best;
}

/// The phone's language as a tag (en-US).
String deviceLocaleTag() => PlatformDispatcher.instance.locale.toLanguageTag();

/// Voices installed for the phone's language, best first. Refreshed when
/// Settings › Voice is opened again, so a voice downloaded in iOS Settings
/// shows up.
final AutoDisposeFutureProvider<List<SystemVoice>> systemVoicesProvider =
    FutureProvider.autoDispose<List<SystemVoice>>((
      ref,
    ) async {
      if (kIsWeb) {
        return const [];
      }
      try {
        final raw = await FlutterTts().getVoices;
        return voicesFor(parseSystemVoices(raw), deviceLocaleTag());
      } on Object {
        return const [];
      }
    });
