/// A cloud voice: spoken by Deepgram's Aura-2 model on Cloudflare Workers
/// AI, through the compass-assist Worker. Keep in step with `VOICES` in
/// workers/assist/src/index.ts.
class CloudVoice {
  const CloudVoice(this.id, this.name, this.description);

  /// The Aura-2 speaker name the Worker passes on.
  final String id;
  final String name;
  final String description;
}

const cloudVoices = <CloudVoice>[
  CloudVoice('thalia', 'Thalia', 'Clear, upbeat'),
  CloudVoice('andromeda', 'Andromeda', 'Warm, casual'),
  CloudVoice('helena', 'Helena', 'Calm, friendly'),
  CloudVoice('apollo', 'Apollo', 'Relaxed, confident'),
  CloudVoice('arcas', 'Arcas', 'Smooth, natural'),
  CloudVoice('aries', 'Aries', 'Warm, energetic'),
];

CloudVoice? cloudVoiceById(String? id) =>
    cloudVoices.where((v) => v.id == id).firstOrNull;

/// Free and Pro cloud speech allowances, in characters a day. Keep in step
/// with `freeSpeechCharsPerDay` and `proSpeechCharsPerDay` in
/// workers/assist/src/limits.ts.
const cloudSpeechFreeCharsPerDay = 2500;
const cloudSpeechProCharsPerDay = 25000;

/// A typical reply ("Got it. The black case has seven pieces.") is about
/// 50 characters; used to put the allowance in replies.
const cloudSpeechCharsPerReply = 50;

/// Replies this short are kept on the phone after the first time, so
/// "Of what?" plays instantly and costs nothing. Matches the Worker's edge
/// cache length.
const cloudSpeechCacheChars = 160;
