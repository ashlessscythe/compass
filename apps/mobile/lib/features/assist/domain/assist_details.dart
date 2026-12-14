import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/features/assist/domain/assist_command.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/voice/domain/voice_editing.dart';

/// Details and a note the smart fallback heard ("medium, little tear on
/// the cuff").
typedef AssistDetails = ({List<AssistField> fields, String? notes});

/// [details] from [command], or null when it carries none.
AssistDetails? assistDetailsOf(AssistCommand command) =>
    command.fields.isEmpty && command.notes == null
    ? null
    : (fields: command.fields, notes: command.notes);

/// Writes [details] onto [item], reading each value the way the voice walk
/// would ("nearly mint" → Near Mint, "levis" → Levi's). Returns the
/// changed item and what was set, in words ("size M", "a note").
({Asset item, List<String> said}) applyAssistDetails(
  Asset item,
  AssistDetails details,
  DomainPack? pack,
) {
  final byKey = {for (final f in allFieldsFor(pack)) f.key: f};
  final said = <String>[];
  var current = item;
  for (final f in details.fields) {
    final field = byKey[f.key];
    final value = field == null ? null : valueFor(field, f.value, pack);
    if (field == null || value == null) {
      continue;
    }
    current = withDetail(current, field, value.stored);
    said.add('${field.label} ${value.spoken}');
  }
  final notes = details.notes;
  if (notes != null) {
    final field = VoiceField.description();
    final value = valueFor(field, notes, pack);
    if (value != null) {
      current = withDetail(current, field, value.stored);
      said.add('a note');
    }
  }
  return (item: current, said: said);
}

/// "size M and a note".
String assistDetailsPhrase(AssistDetails details, DomainPack? pack) {
  final labels = {for (final f in allFieldsFor(pack)) f.key: f.label};
  final parts = [
    for (final f in details.fields) '${labels[f.key] ?? 'detail'} ${f.value}',
    if (details.notes != null) 'a note',
  ];
  if (parts.length < 2) {
    return parts.join();
  }
  return '${parts.take(parts.length - 1).join(', ')} and ${parts.last}';
}
