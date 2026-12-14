import 'package:compass/features/voice/application/apple_speech_analyzer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const methods = MethodChannel('compass/speech_analyzer');
  const events = EventChannel('compass/speech_analyzer/events');

  late List<String> calls;
  MockStreamHandlerEventSink? sink;

  setUp(() {
    calls = [];
    messenger
      ..setMockMethodCallHandler(methods, (call) async {
        calls.add(call.method);
        if (call.method == 'stop') {
          // iOS finishes the last words, then sends them as final.
          sink?.success({'type': 'final', 'text': 'add a ring'});
        }
        return null;
      })
      ..setMockStreamHandler(
        events,
        MockStreamHandler.inline(
          onListen: (_, s) => sink = s,
          onCancel: (_) => sink = null,
        ),
      );
  });

  tearDown(() {
    messenger
      ..setMockMethodCallHandler(methods, null)
      ..setMockStreamHandler(events, null);
  });

  test('a pause after words ends the turn with the final transcript', () async {
    final analyzer = AppleSpeechAnalyzer();
    final heard = <(String, bool)>[];
    var ended = false;
    await analyzer.listen(
      pauseFor: const Duration(milliseconds: 80),
      onWords: (w, {required isFinal}) => heard.add((w, isFinal)),
      onEnd: () => ended = true,
    );
    sink!.success({'type': 'words', 'text': 'add a'});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // Still talking: the pause starts over.
    sink!.success({'type': 'words', 'text': 'add a ring'});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(calls, ['start']);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(calls, ['start', 'stop']);
    expect(heard, [
      ('add a', false),
      ('add a ring', false),
      ('add a ring', true),
    ]);
    expect(ended, isFalse);
    expect(analyzer.isListening, isFalse);
  });

  test('silence ends the turn without words', () async {
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call.method);
      if (call.method == 'stop') {
        sink?.success({'type': 'final', 'text': ''});
      }
      return null;
    });
    final analyzer = AppleSpeechAnalyzer();
    var ended = false;
    await analyzer.listen(
      pauseFor: const Duration(milliseconds: 40),
      onWords: (_, {required isFinal}) => fail('nothing was said'),
      onEnd: () => ended = true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(ended, isTrue);
  });

  test('an error ends the turn', () async {
    final analyzer = AppleSpeechAnalyzer();
    var ended = false;
    await analyzer.listen(
      pauseFor: const Duration(seconds: 5),
      onWords: (_, {required isFinal}) {},
      onEnd: () => ended = true,
    );
    sink!.success({'type': 'error', 'message': 'boom'});
    await Future<void>.delayed(Duration.zero);
    expect(ended, isTrue);
    await analyzer.cancel();
  });

  test('cancel stops without reporting', () async {
    final analyzer = AppleSpeechAnalyzer();
    var reported = false;
    await analyzer.listen(
      pauseFor: const Duration(milliseconds: 30),
      onWords: (_, {required isFinal}) => reported = true,
      onEnd: () => reported = true,
    );
    await analyzer.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(calls, ['start', 'cancel']);
    expect(reported, isFalse);
  });
}
