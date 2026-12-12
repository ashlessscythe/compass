/// How voice mode talks: Settings › Voice › Speaking style.
///
/// Each style sets how fast the voice speaks, how long it waits for you to
/// finish, and how many words it uses: Slow says "Okay, what's the trim
/// color?", Normal "Trim color?" with a short "Got it", Fast just the bare
/// question.
enum VoiceStyle {
  slow('Slow', 'Full sentences, spoken slowly. Waits a little longer.'),
  normal('Normal', 'Short sentences at an everyday pace.'),
  fast('Fast', 'Just the question, spoken quickly.');

  const VoiceStyle(this.label, this.blurb);

  final String label;
  final String blurb;

  /// flutter_tts rate: 0.5 is iOS's everyday pace.
  double get speechRate => switch (this) {
    VoiceStyle.slow => 0.42,
    VoiceStyle.normal => 0.5,
    VoiceStyle.fast => 0.58,
  };

  /// Silence that ends a turn. Fast and Normal keep the 1.8 s Tony settled
  /// on; Slow gives a bit more room.
  Duration get endOfSpeechPause => switch (this) {
    VoiceStyle.slow => const Duration(milliseconds: 2500),
    VoiceStyle.normal || VoiceStyle.fast => const Duration(
      milliseconds: 1800,
    ),
  };

  /// One of three takes on a reply; [slow] and [fast] fall back to
  /// [normal].
  String pick(String normal, {String? slow, String? fast}) => switch (this) {
    VoiceStyle.slow => slow ?? normal,
    VoiceStyle.normal => normal,
    VoiceStyle.fast => fast ?? normal,
  };

  static VoiceStyle fromName(String? name) => VoiceStyle.values.firstWhere(
    (s) => s.name == name,
    orElse: () => VoiceStyle.normal,
  );
}
