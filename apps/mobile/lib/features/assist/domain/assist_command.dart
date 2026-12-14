/// The structured command a language model hands back when Compass's own
/// rules couldn't read a sentence. It mirrors what the rules produce, so it
/// runs through the same paths (and the same confirm step).
///
/// There is no delete: voice and quick add never delete.
library;

enum AssistKind {
  add,
  move,
  goTo,
  look,
  whereAmI,
  whatsIn,
  describe,
  whereIs,
  editDetails,
  setDetails,
  help,
  none;

  static AssistKind parse(Object? value) => AssistKind.values.firstWhere(
    (k) => k.name == value,
    orElse: () => AssistKind.none,
  );

  /// Kinds that change the inventory, so they're confirmed first.
  bool get writes =>
      this == AssistKind.add ||
      this == AssistKind.move ||
      this == AssistKind.setDetails;
}

enum AssistItemKind {
  item,
  container,
  place;

  static AssistItemKind parse(Object? value) => AssistItemKind.values
      .firstWhere((k) => k.name == value, orElse: () => AssistItemKind.item);
}

class AssistItem {
  const AssistItem(this.name, {this.quantity = 1});

  final String name;
  final int quantity;
}

class AssistField {
  const AssistField(this.key, this.value);

  final String key;
  final String value;
}

class AssistCommand {

  const AssistCommand({
    required this.kind,
    this.itemKind = AssistItemKind.item,
    this.items = const [],
    this.subjectId,
    this.subject,
    this.target = const [],
    this.fields = const [],
    this.notes,
    this.confidence = 1,
  });
  /// Reads (and re-checks) a model's JSON. Ids and field keys the request
  /// didn't offer are dropped, so a reply can't point at things that
  /// don't exist.
  factory AssistCommand.fromJson(
    Object? json, {
    Set<String> itemIds = const {},
    Set<String> fieldKeys = const {},
  }) {
    if (json is! Map) {
      return none;
    }
    final kind = AssistKind.parse(json['kind']);
    if (kind == AssistKind.none) {
      return none;
    }
    String? text(Object? v, [int max = 120]) {
      if (v is! String) {
        return null;
      }
      final t = v.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isEmpty || t == 'null') {
        return null;
      }
      return t.length > max ? t.substring(0, max) : t;
    }

    final items = <AssistItem>[
      for (final e in (json['items'] as List?) ?? const [])
        if (e is Map && text(e['name']) != null)
          AssistItem(
            text(e['name'])!,
            quantity: ((e['quantity'] as num?)?.round() ?? 1).clamp(1, 99),
          ),
    ];
    final id = json['subjectId'];
    final confidence = (json['confidence'] as num?)?.toDouble() ?? 0.5;
    return AssistCommand(
      kind: kind,
      itemKind: AssistItemKind.parse(json['itemKind']),
      items: items.take(8).toList(growable: false),
      subjectId: id is String && itemIds.contains(id) ? id : null,
      subject: text(json['subject']),
      target: [
        for (final t in (json['target'] as List?) ?? const [])
          if (text(t) != null) text(t)!,
      ].take(4).toList(growable: false),
      fields: [
        for (final f in (json['fields'] as List?) ?? const [])
          if (f is Map &&
              f['key'] is String &&
              fieldKeys.contains(f['key']) &&
              text(f['value']) != null)
            AssistField(f['key'] as String, text(f['value'])!),
      ].take(12).toList(growable: false),
      notes: text(json['notes'], 500),
      confidence: confidence.clamp(0, 1),
    );
  }

  static const none = AssistCommand(kind: AssistKind.none, confidence: 0);

  final AssistKind kind;
  final AssistItemKind itemKind;
  final List<AssistItem> items;

  /// One of the request's candidate items, when the sentence is about it.
  final String? subjectId;

  /// The thing talked about, in words, when it isn't a candidate.
  final String? subject;

  /// Where, innermost first: `[Bin, Garage]`.
  final List<String> target;
  final List<AssistField> fields;
  final String? notes;

  /// 0..1: how sure the model is this was meant for the app.
  final double confidence;

  bool get isNone => kind == AssistKind.none;

  /// "add 2 blue jackets, a hat to the bin in the garage": the add as the
  /// quick add parser reads it, so the rules plan it.
  String? get addSentence {
    if (kind != AssistKind.add || items.isEmpty) {
      return null;
    }
    final verb = itemKind == AssistItemKind.item ? 'add' : 'make';
    final named = itemKind == AssistItemKind.place && items.length == 1
        ? 'a place called "${items.single.name}"'
        : items
              .map((i) {
                final name = i.name.replaceAll('"', '');
                return i.quantity > 1 ? '${i.quantity} "$name"' : '"$name"';
              })
              .join(', ');
    final where = target.isEmpty
        ? ''
        : ' in ${target.map((t) => '"${t.replaceAll('"', '')}"').join(' in ')}';
    return '$verb $named$where';
  }
}
