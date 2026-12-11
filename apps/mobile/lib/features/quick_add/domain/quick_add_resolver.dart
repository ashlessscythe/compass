import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:compass/core/domain/entities/container.dart';
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';

/// Matches a parsed sentence against the places and containers that exist,
/// and works out what has to be created. Pure, so the sheet can re-run it on
/// every keystroke for a live preview.
enum QuickAddNodeKind { place, container }

/// A place or container that already exists.
class QuickAddNode {
  const QuickAddNode({
    required this.kind,
    required this.id,
    required this.name,
    required this.path,
  });

  final QuickAddNodeKind kind;
  final String id;
  final String name;

  /// "Kitchen / Shelf", for telling two matches apart.
  final String path;

  String get key => '${kind.name}:$id';
}

/// The page the sheet was opened from; bare sentences land here.
class QuickAddScope {
  const QuickAddScope({this.locationId, this.containerId});

  const QuickAddScope.home() : locationId = null, containerId = null;

  final String? locationId;
  final String? containerId;

  bool get isHome => locationId == null && containerId == null;
}

enum QuickAddStepStatus { existing, create, choose, pending }

/// One "where" in the path, outermost first.
class QuickAddStep {
  const QuickAddStep({
    required this.segment,
    required this.name,
    required this.kind,
    required this.status,
    this.node,
    this.candidates = const [],
  });

  /// Index into [QuickAddCommand.targets] (innermost is 0).
  final int segment;
  final String name;
  final QuickAddNodeKind kind;
  final QuickAddStepStatus status;
  final QuickAddNode? node;
  final List<QuickAddNode> candidates;
}

class QuickAddPlan {
  const QuickAddPlan({
    required this.command,
    required this.steps,
    this.anchor,
    this.existingSubject,
    this.problem,
  });

  final QuickAddCommand command;

  /// The path from the outermost name to the innermost.
  final List<QuickAddStep> steps;

  /// Where the path starts (the current page), or null for the top level.
  final QuickAddNode? anchor;

  /// A container or place with the same name already in the target.
  final QuickAddNode? existingSubject;

  /// Why this cannot run yet, as a hint to show under the field.
  final String? problem;

  bool get needsChoice =>
      steps.any((step) => step.status == QuickAddStepStatus.choose);

  int get newParents =>
      steps.where((step) => step.status == QuickAddStepStatus.create).length;

  bool get canRun => problem == null;

  /// Nothing says where, and there is no page to fall back on.
  bool get needsWhere =>
      steps.isEmpty && anchor == null && command.kind != QuickAddKind.place;

  /// Where the new thing ends up: the innermost step, else the anchor.
  QuickAddStepTarget get target {
    if (steps.isNotEmpty) {
      final last = steps.last;
      return QuickAddStepTarget(kind: last.kind, node: last.node, step: last);
    }
    return QuickAddStepTarget(kind: anchor?.kind, node: anchor);
  }
}

class QuickAddStepTarget {
  const QuickAddStepTarget({this.kind, this.node, this.step});

  final QuickAddNodeKind? kind;
  final QuickAddNode? node;
  final QuickAddStep? step;
}

/// Words that usually name something you put things in, so a new one under a
/// place is made as a container rather than a nested place.
const _containerNouns = {
  'box',
  'bin',
  'crate',
  'drawer',
  'bag',
  'case',
  'jar',
  'tub',
  'tote',
  'chest',
  'binder',
  'deck',
  'folder',
  'basket',
  'tin',
  'pouch',
  'tray',
  'container',
  'suitcase',
  'backpack',
  'safe',
  'envelope',
  'sleeve',
  'organizer',
};

class QuickAddResolver {
  QuickAddResolver({
    required List<Location> locations,
    required List<Container> containers,
  }) : _locations = {for (final l in locations) l.id: l},
       _containers = {for (final c in containers) c.id: c};

  final Map<String, Location> _locations;
  final Map<String, Container> _containers;

  /// Resolves [command] from [scope]. [pins] fixes a step's match after the
  /// user picks one: segment index to [QuickAddNode.key].
  QuickAddPlan resolve(
    QuickAddCommand command, {
    QuickAddScope scope = const QuickAddScope.home(),
    Map<int, String> pins = const {},
  }) {
    final anchor = _anchorFor(scope);
    final steps = <QuickAddStep>[];
    final segments = command.targets.length;

    var parent = anchor;
    var parentKnown = true;
    var blocked = false;

    for (var i = segments - 1; i >= 0; i--) {
      final name = command.targets[i];
      final outermost = i == segments - 1;
      final innermost = i == 0;

      if (blocked) {
        steps.add(
          QuickAddStep(
            segment: i,
            name: name,
            kind: QuickAddNodeKind.container,
            status: QuickAddStepStatus.pending,
          ),
        );
        continue;
      }

      List<QuickAddNode> candidates;
      if (!parentKnown) {
        candidates = const [];
      } else if (outermost) {
        candidates = _bestMatches(name, _allNodes());
        // Several matches, but one is right here: take that one.
        if (candidates.length > 1 && anchor != null) {
          final local = candidates
              .where((c) => c.key == anchor.key || _isUnder(c, anchor))
              .toList();
          if (local.length == 1) {
            candidates = local;
          }
        }
      } else {
        candidates = _bestMatches(name, _descendantsOf(parent!));
      }

      final pinned = pins[i];
      if (pinned != null) {
        final match = candidates.firstWhereOrNull((c) => c.key == pinned);
        if (match != null) {
          candidates = [match];
        }
      }

      if (candidates.length == 1) {
        final node = candidates.single;
        steps.add(
          QuickAddStep(
            segment: i,
            name: node.name,
            kind: node.kind,
            status: QuickAddStepStatus.existing,
            node: node,
          ),
        );
        parent = node;
        parentKnown = true;
        continue;
      }

      if (candidates.length > 1) {
        steps.add(
          QuickAddStep(
            segment: i,
            name: name,
            kind: candidates.first.kind,
            status: QuickAddStepStatus.choose,
            candidates: candidates,
          ),
        );
        blocked = true;
        continue;
      }

      // Nothing matches: make it. Under a container it must be a container;
      // at the top level it is a place; under a place it depends on the word
      // and on whether an item has to go straight into it.
      final previousKind = steps.isEmpty ? anchor?.kind : steps.last.kind;
      final QuickAddNodeKind kind;
      if (previousKind == QuickAddNodeKind.container) {
        kind = QuickAddNodeKind.container;
      } else if (previousKind == null) {
        kind = QuickAddNodeKind.place;
      } else if (command.kind == QuickAddKind.place) {
        kind = QuickAddNodeKind.place;
      } else if (_looksLikeContainer(name) ||
          (innermost && command.kind == QuickAddKind.item)) {
        kind = QuickAddNodeKind.container;
      } else {
        kind = QuickAddNodeKind.place;
      }
      steps.add(
        QuickAddStep(
          segment: i,
          name: name,
          kind: kind,
          status: QuickAddStepStatus.create,
        ),
      );
      parent = null;
      parentKnown = false;
    }

    final plan = QuickAddPlan(
      command: command,
      steps: steps,
      anchor: anchor,
    );
    final problem = _problemFor(plan);
    final existing = problem == null ? _existingSubject(plan) : null;
    return QuickAddPlan(
      command: command,
      steps: steps,
      anchor: anchor,
      problem: problem,
      existingSubject: existing,
    );
  }

  String? _problemFor(QuickAddPlan plan) {
    final command = plan.command;
    final target = plan.target;
    if (plan.steps.isEmpty &&
        plan.anchor == null &&
        command.kind != QuickAddKind.place) {
      return 'Say where it goes, like “… in the kitchen”, '
          'or open a place first.';
    }
    if (command.kind == QuickAddKind.place &&
        target.kind == QuickAddNodeKind.container) {
      return 'A place can’t go inside a container.';
    }
    if (plan.steps.isNotEmpty) {
      final outer = plan.steps.first;
      if (outer.status == QuickAddStepStatus.create &&
          plan.anchor == null &&
          outer.kind == QuickAddNodeKind.place &&
          plan.steps.length == 1 &&
          command.kind == QuickAddKind.item &&
          _looksLikeContainer(outer.name)) {
        // "add ring to the red crate" at home, with no red crate anywhere.
        return 'No “${outer.name}” yet. Say where it is, like '
            '“… to the ${outer.name.toLowerCase()} in the bedroom”.';
      }
    }
    return null;
  }

  QuickAddNode? _existingSubject(QuickAddPlan plan) {
    if (plan.command.kind == QuickAddKind.item ||
        plan.command.isList ||
        plan.needsChoice) {
      return null;
    }
    final target = plan.target;
    final parentId = target.node?.id;
    if (target.node == null && plan.steps.isNotEmpty) {
      return null;
    }
    final wanted = normalizeQuickAddName(plan.command.name);
    if (plan.command.kind == QuickAddKind.container) {
      if (parentId == null) {
        return null;
      }
      for (final c in _containers.values) {
        final here = target.kind == QuickAddNodeKind.container
            ? c.parentContainerId == parentId
            : c.locationId == parentId && c.parentContainerId == null;
        if (here && normalizeQuickAddName(c.name) == wanted) {
          return _containerNode(c);
        }
      }
      return null;
    }
    for (final l in _locations.values) {
      if (l.parentLocationId == parentId &&
          normalizeQuickAddName(l.name) == wanted) {
        return _locationNode(l);
      }
    }
    return null;
  }

  QuickAddNode? _anchorFor(QuickAddScope scope) {
    if (scope.containerId != null) {
      final c = _containers[scope.containerId];
      if (c != null) {
        return _containerNode(c);
      }
    }
    if (scope.locationId != null) {
      final l = _locations[scope.locationId];
      if (l != null) {
        return _locationNode(l);
      }
    }
    return null;
  }

  /// Every place and container, containers most recently touched first.
  List<QuickAddNode> get allNodes {
    final boxes = [..._containers.values]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return [
      ...boxes.map(_containerNode),
      ..._locations.values.map(_locationNode),
    ];
  }

  Iterable<QuickAddNode> _allNodes() sync* {
    yield* _locations.values.map(_locationNode);
    yield* _containers.values.map(_containerNode);
  }

  /// Everything nested anywhere under [node].
  Iterable<QuickAddNode> _descendantsOf(QuickAddNode node) {
    return _allNodes().where((candidate) => _isUnder(candidate, node));
  }

  bool _isUnder(QuickAddNode candidate, QuickAddNode ancestor) {
    if (candidate.key == ancestor.key) {
      return false;
    }
    if (candidate.kind == QuickAddNodeKind.place) {
      if (ancestor.kind != QuickAddNodeKind.place) {
        return false;
      }
      return _placeIsUnder(candidate.id, ancestor.id);
    }
    // Walk up the container chain, then the place chain.
    var current = _containers[candidate.id];
    var guard = 0;
    while (current != null && guard++ < 1000) {
      final parentId = current.parentContainerId;
      if (parentId == null) {
        break;
      }
      if (ancestor.kind == QuickAddNodeKind.container &&
          parentId == ancestor.id) {
        return true;
      }
      current = _containers[parentId];
    }
    if (ancestor.kind == QuickAddNodeKind.container) {
      return false;
    }
    final locationId = current?.locationId;
    if (locationId == null) {
      return false;
    }
    return locationId == ancestor.id || _placeIsUnder(locationId, ancestor.id);
  }

  bool _placeIsUnder(String placeId, String ancestorId) {
    var current = _locations[placeId];
    var guard = 0;
    while (current?.parentLocationId != null && guard++ < 1000) {
      if (current!.parentLocationId == ancestorId) {
        return true;
      }
      current = _locations[current.parentLocationId];
    }
    return false;
  }

  QuickAddNode _locationNode(Location l) => QuickAddNode(
    kind: QuickAddNodeKind.place,
    id: l.id,
    name: l.name,
    path: l.path ?? l.name,
  );

  QuickAddNode _containerNode(Container c) => QuickAddNode(
    kind: QuickAddNodeKind.container,
    id: c.id,
    name: c.name,
    path: _containerPath(c),
  );

  String _containerPath(Container c) {
    final names = <String>[c.name];
    var current = c;
    var guard = 0;
    while (current.parentContainerId != null && guard++ < 1000) {
      final parent = _containers[current.parentContainerId];
      if (parent == null) {
        break;
      }
      names.add(parent.name);
      current = parent;
    }
    final place = current.locationId == null
        ? null
        : _locations[current.locationId];
    if (place != null) {
      names.add(place.path ?? place.name);
    }
    return names.reversed.join(' / ');
  }
}

/// The best-scoring nodes for [query]: exact names win over near spellings,
/// which win over partial names ("crate" finds "Red crate").
List<QuickAddNode> _bestMatches(String query, Iterable<QuickAddNode> nodes) {
  final wanted = normalizeQuickAddName(query);
  if (wanted.isEmpty) {
    return const [];
  }
  var best = 0.0;
  final scored = <(QuickAddNode, double)>[];
  for (final node in nodes) {
    final score = quickAddMatchScore(wanted, normalizeQuickAddName(node.name));
    if (score <= 0) {
      continue;
    }
    scored.add((node, score));
    best = math.max(best, score);
  }
  if (best == 0) {
    return const [];
  }
  return [
    for (final (node, score) in scored)
      if (score == best) node,
  ];
}

/// 1 for the same name, 0.9 for a small typo, 0.7 when every typed word is in
/// the name, else 0. Both sides already normalized.
double quickAddMatchScore(String wanted, String name) {
  if (wanted == name) {
    return 1;
  }
  if (wanted.length >= 4 && name.length >= 4) {
    final distance = _levenshtein(wanted, name);
    final allowed = math.max(wanted.length, name.length) <= 6 ? 1 : 2;
    if (distance <= allowed) {
      return 0.9;
    }
  }
  if (wanted.length >= 3) {
    final nameWords = name.split(' ').toSet();
    final wantedWords = wanted.split(' ');
    if (wantedWords.every(nameWords.contains)) {
      return 0.7;
    }
  }
  return 0;
}

bool _looksLikeContainer(String name) {
  final words = normalizeQuickAddName(name).split(' ');
  return words.isNotEmpty && _containerNouns.contains(words.last);
}

int _levenshtein(String a, String b) {
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0);
    current[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      current[j] = math.min(
        math.min(current[j - 1] + 1, previous[j] + 1),
        previous[j - 1] + cost,
      );
    }
    previous = current;
  }
  return previous[b.length];
}
