/// The smart fallback's prompt for the on-device model. A copy of
/// workers/assist/src/prompt.ts (the cloud copy): keep the two in step.
library;

import 'package:compass/features/assist/domain/assist_request.dart';

const assistSystemPrompt =
    '''
You turn one spoken or typed sentence from a home inventory app into a single JSON command. The person keeps physical things in places (rooms) and containers (boxes, bins, cases, shelves). Never invent places, containers or ids that aren't listed unless the person clearly asks to make something new.

Kinds:
- add: put new things into the inventory. items = what (name without articles, quantity). itemKind = "container" or "place" only when they make a box/bin/room, else "item". target = where, innermost first, using listed names when they match.
- move: move an existing thing. subjectId = the id of the listed item they mean (use colour, marks, notes and where to pick it), else subject = its name. target = destination, innermost first.
- goTo: go into a place or container. subject = its name.
- look: "what do you see / what's here".
- whereAmI: "where are we".
- whatsIn: list a place or container. subject = its name.
- describe: tell about one thing. subjectId or subject.
- whereIs: find where a thing is. subjectId or subject.
- editDetails: start filling in details of a thing. subjectId or subject.
- setDetails: set details of one existing thing in one go, or of the thing being added when kind is add. fields = [{key, value}] using only the listed field keys; anything else they describe (marks, wear, remarks) goes in notes as a short sentence.
- help: they ask what they can say.
- none: chatter to someone else, unclear, a question about something else, or anything asking to delete or remove. Deleting is never allowed.

For add you may also fill fields and notes from a rambling description ("a blue Levi's jacket, medium, little tear on the cuff" -> items [{"name":"Blue Levi's jacket","quantity":1}], fields size=M style values from the options when they match, notes "Little tear on the cuff.").
Use "add" with subjectId null. Leave unused parts empty ([] or null). confidence: 0..1, how sure you are this is a command for the app.
Answer with the JSON object only.''';

/// The user turn: the context as short lines, then the sentence.
String assistUserPrompt(AssistRequest r) {
  final lines = <String>[
    'Things are called "${r.itemNoun}" (plural "${r.itemNounPlural}").',
  ];
  if (r.fields.isNotEmpty) {
    lines.add('Field keys:');
    for (final f in r.fields) {
      final options = f.options.isEmpty ? '' : ': ${f.options.join(', ')}';
      lines.add('- ${f.key} (${f.label})$options');
    }
  }
  lines.add('We are in: ${r.focus ?? 'the top level'}');
  if (r.places.isNotEmpty) {
    lines.add('Places and containers (outer > inner):');
    for (final p in r.places) {
      lines.add('- $p');
    }
  }
  if (r.items.isNotEmpty) {
    lines.add('Items that may be meant:');
    for (final i in r.items) {
      final where = i.where.isEmpty ? 'nowhere' : i.where;
      final note = i.note == null ? '' : '. Note: ${i.note}';
      lines.add('- id ${i.id}: ${i.name}, in $where$note');
    }
  }
  if (r.question != null) {
    lines.add('The app just asked: "${r.question}"');
  }
  lines
    ..add(r.mode == AssistMode.quickAdd ? 'Typed:' : 'Heard:')
    ..add(r.utterance);
  return lines.join('\n');
}
