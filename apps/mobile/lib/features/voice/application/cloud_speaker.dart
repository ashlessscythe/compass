import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:compass/features/assist/application/assist_backends.dart';
import 'package:compass/features/assist/application/assist_providers.dart';
import 'package:compass/features/voice/domain/cloud_voices.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// Plays an MP3 file and completes when it has finished.
abstract class SpeechPlayer {
  Future<void> play(String path);

  Future<void> stop();

  Future<void> dispose();
}

/// audioplayers, set up like the phone's voice: plain playback, so replies
/// follow the media volume and reach AirPods over A2DP (play-and-record put
/// them on the headset's call profile, at call volume).
class AudioSpeechPlayer implements SpeechPlayer {
  /// Made on first use, so a voice session that never plays cloud audio
  /// doesn't start the audio plugin.
  AudioPlayer? _instance;
  AudioPlayer get _player => _instance ??= AudioPlayer();
  Completer<void>? _playing;

  static final _context = AudioContext(
    iOS: AudioContextIOS(
      options: const {AVAudioSessionOptions.duckOthers},
    ),
    android: const AudioContextAndroid(
      contentType: AndroidContentType.speech,
      audioFocus: AndroidAudioFocus.gainTransientMayDuck,
    ),
  );

  @override
  Future<void> play(String path) async {
    // Set each time: listening switches the session category in between.
    await _player.setAudioContext(_context);
    final playing = _playing = Completer<void>();
    final done = _player.onPlayerComplete.listen((_) {
      if (!playing.isCompleted) {
        playing.complete();
      }
    });
    try {
      await _player.play(DeviceFileSource(path, mimeType: 'audio/mpeg'));
      // stop() also ends the wait; the timeout is a backstop for a player
      // that never reports completion.
      await playing.future.timeout(
        const Duration(seconds: 60),
        onTimeout: () {},
      );
    } finally {
      await done.cancel();
    }
  }

  @override
  Future<void> stop() async {
    final playing = _playing;
    if (playing != null && !playing.isCompleted) {
      playing.complete();
    }
    await _instance?.stop();
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _instance?.dispose();
  }
}

/// Fetches cloud speech: the Worker in the app, a fake in tests.
typedef SpeechFetcher = Future<CloudSpeech> Function(String text, String voice);

/// Speaks replies in a cloud voice (Settings › Voice › Voice), and says
/// when it can't so the phone's own voice speaks instead: offline, slow,
/// over the allowance or rate limited. After a failure it stays out of the
/// way for a while, so replies don't wait on a network that isn't there.
class CloudSpeaker {
  CloudSpeaker({
    required this.voice,
    required SpeechFetcher fetch,
    SpeechPlayer? player,
    Future<Directory> Function()? cacheDir,
    DateTime Function()? clock,
  }) : _fetch = fetch,
       _player = player ?? AudioSpeechPlayer(),
       _cacheDir = cacheDir ?? _defaultCacheDir,
       _clock = clock ?? DateTime.now;

  /// The Aura voice id (see cloud_voices.dart).
  final String voice;

  final SpeechFetcher _fetch;
  final SpeechPlayer _player;
  final Future<Directory> Function() _cacheDir;
  final DateTime Function() _clock;

  DateTime? _pausedUntil;
  bool _stopped = false;

  /// Replies kept on the phone; the oldest go past this.
  static const maxCachedReplies = 300;

  /// Why the last reply wasn't spoken in the cloud voice, for tests and
  /// the stats.
  String? lastFallback;

  static Future<Directory> _defaultCacheDir() async {
    final base = await getApplicationCacheDirectory();
    return Directory('${base.path}/cloud_speech');
  }

  /// Whether the cloud voice is resting after a failure or a limit.
  bool get paused {
    final until = _pausedUntil;
    return until != null && _clock().isBefore(until);
  }

  /// Speaks [text]; true when the cloud voice said it, false when the
  /// phone's voice should.
  Future<bool> speak(String text) async {
    _stopped = false;
    final words = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (words.isEmpty) {
      return true;
    }
    if (words.length > 600) {
      lastFallback = 'too_long';
      return false;
    }
    final file = await _cachedFile(words);
    if (file != null && file.existsSync()) {
      return _play(file, cached: true);
    }
    if (paused) {
      lastFallback = 'paused';
      return false;
    }
    final answer = await _fetch(words, voice);
    if (_stopped) {
      // Stopped (the person tapped the mic) while it was on the way.
      return true;
    }
    switch (answer) {
      case SpeechGot(:final mp3):
        final target = file ?? await _scratchFile();
        if (target == null) {
          lastFallback = 'no_storage';
          return false;
        }
        await target.writeAsBytes(mp3, flush: true);
        final spoken = await _play(target, cached: false);
        if (file == null) {
          unawaited(_deleteQuietly(target));
        } else {
          unawaited(_trim(target.parent));
        }
        return spoken;
      case SpeechLimited(:final reason, :final retryAfter):
        lastFallback = 'limited_$reason';
        _pausedUntil = _clock().add(
          retryAfter < const Duration(minutes: 1)
              ? const Duration(minutes: 1)
              : retryAfter,
        );
        return false;
      case SpeechFailed(:final reason):
        lastFallback = reason;
        _pausedUntil = _clock().add(const Duration(minutes: 2));
        return false;
    }
  }

  Future<bool> _play(File file, {required bool cached}) async {
    try {
      await _player.play(file.path);
      lastFallback = null;
      return true;
    } on Object {
      lastFallback = 'player';
      if (cached) {
        unawaited(_deleteQuietly(file));
      }
      return false;
    }
  }

  Future<void> stop() async {
    _stopped = true;
    try {
      await _player.stop();
    } on Object {
      // Nothing was playing.
    }
  }

  Future<void> dispose() async {
    _stopped = true;
    try {
      await _player.dispose();
    } on Object {
      // Already gone.
    }
  }

  /// Where a short reply is kept, or null when it's too long to keep.
  Future<File?> _cachedFile(String words) async {
    if (words.length > cloudSpeechCacheChars) {
      return null;
    }
    try {
      final dir = await _cacheDir();
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      return File('${dir.path}/${cloudSpeechCacheKey(voice, words)}.mp3');
    } on Object {
      return null;
    }
  }

  Future<File?> _scratchFile() async {
    try {
      final dir = await _cacheDir();
      final scratch = Directory('${dir.path}/scratch');
      if (!scratch.existsSync()) {
        await scratch.create(recursive: true);
      }
      return File(
        '${scratch.path}/${_clock().microsecondsSinceEpoch}.mp3',
      );
    } on Object {
      return null;
    }
  }

  /// Keeps the newest [maxCachedReplies] replies.
  Future<void> _trim(Directory dir) async {
    try {
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.mp3'))
          .toList();
      if (files.length <= maxCachedReplies) {
        return;
      }
      files.sort(
        (a, b) => a.statSync().modified.compareTo(b.statSync().modified),
      );
      for (final f in files.take(files.length - maxCachedReplies)) {
        await _deleteQuietly(f);
      }
    } on Object {
      // The cache is a nicety.
    }
  }

  static Future<void> _deleteQuietly(File f) async {
    try {
      await f.delete();
    } on Object {
      // Already gone.
    }
  }
}

/// Makes a [CloudSpeaker] for a voice id, talking to the compass-assist
/// Worker (tests swap in fakes).
final Provider<CloudSpeaker Function(String voice)>
cloudSpeakerFactoryProvider = Provider(
  (ref) =>
      (voice) => CloudSpeaker(
        voice: voice,
        fetch: ref.read(cloudAssistProvider).speak,
      ),
);

/// A file name for [voice] saying [words]: two 32-bit FNV-1a hashes over
/// both (32-bit so it's the same on every platform), so the same reply in
/// the same voice is found again.
@visibleForTesting
String cloudSpeechCacheKey(String voice, String words) {
  final bytes = utf8.encode('$voice|${words.toLowerCase()}');
  int fnv(int seed) {
    var hash = seed;
    for (final b in bytes) {
      hash ^= b;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }

  String hex(int n) => n.toRadixString(16).padLeft(8, '0');
  return '${voice}_${hex(fnv(0x811c9dc5))}${hex(fnv(0x050c5d1f))}';
}
