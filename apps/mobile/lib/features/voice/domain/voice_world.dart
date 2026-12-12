import 'package:collection/collection.dart';
import 'package:compass/core/domain/entities/asset.dart';
import 'package:compass/core/domain/entities/container.dart';
import 'package:compass/core/domain/entities/location.dart';
import 'package:compass/features/domains/domain/domain_pack.dart';
import 'package:compass/features/quick_add/domain/quick_add_parser.dart';
import 'package:compass/features/quick_add/domain/quick_add_resolver.dart';

/// A read-only snapshot of everything voice mode can talk about: places,
/// containers and (this pack's) items, plus the pack's words.
class VoiceWorld {
  VoiceWorld({
    required List<Location> locations,
    required List<Container> containers,
    required List<Asset> assets,
    this.pack,
  }) : _locations = {for (final l in locations) l.id: l},
       _containers = {for (final c in containers) c.id: c},
       assets = List.unmodifiable(assets),
       resolver = QuickAddResolver(
         locations: locations,
         containers: containers,
       );

  final Map<String, Location> _locations;
  final Map<String, Container> _containers;
  final List<Asset> assets;
  final DomainPack? pack;
  final QuickAddResolver resolver;

  DomainPackVoice get voice => pack?.voice ?? DomainPackVoice.fallback;

  QuickAddNode? nodeFor(QuickAddNodeKind kind, String id) {
    if (kind == QuickAddNodeKind.place) {
      final l = _locations[id];
      return l == null ? null : placeNode(l);
    }
    final c = _containers[id];
    return c == null ? null : containerNode(c);
  }

  /// [node] as it is now, or null when it was deleted.
  QuickAddNode? refresh(QuickAddNode? node) =>
      node == null ? null : nodeFor(node.kind, node.id);

  QuickAddNode placeNode(Location l) => QuickAddNode(
    kind: QuickAddNodeKind.place,
    id: l.id,
    name: l.name,
    path: l.path ?? l.name,
  );

  QuickAddNode containerNode(Container c) => _containerNodes[c.id]!;

  late final Map<String, QuickAddNode> _containerNodes = {
    for (final n in resolver.allNodes)
      if (n.kind == QuickAddNodeKind.container) n.id: n,
  };

  /// What holds [node]: its parent container, else its place, else null.
  QuickAddNode? parentOf(QuickAddNode node) {
    if (node.kind == QuickAddNodeKind.place) {
      final parentId = _locations[node.id]?.parentLocationId;
      return parentId == null
          ? null
          : nodeFor(QuickAddNodeKind.place, parentId);
    }
    final c = _containers[node.id];
    if (c == null) {
      return null;
    }
    if (c.parentContainerId != null) {
      return nodeFor(QuickAddNodeKind.container, c.parentContainerId!);
    }
    return c.locationId == null
        ? null
        : nodeFor(QuickAddNodeKind.place, c.locationId!);
  }

  /// Where [asset] sits, innermost first.
  List<QuickAddNode> chainOfAsset(Asset asset) {
    final start = asset.containerId != null
        ? nodeFor(QuickAddNodeKind.container, asset.containerId!)
        : asset.locationId != null
        ? nodeFor(QuickAddNodeKind.place, asset.locationId!)
        : null;
    return start == null ? const [] : [start, ...chainOf(start)];
  }

  /// [node]'s ancestors, innermost first.
  List<QuickAddNode> chainOf(QuickAddNode node) {
    final out = <QuickAddNode>[];
    var current = parentOf(node);
    var guard = 0;
    while (current != null && guard++ < 100) {
      out.add(current);
      current = parentOf(current);
    }
    return out;
  }

  bool isWithin(QuickAddNode node, QuickAddNode? ancestor) {
    if (ancestor == null) {
      return true;
    }
    return node.key == ancestor.key ||
        chainOf(node).any((n) => n.key == ancestor.key);
  }

  bool assetIsWithin(Asset asset, QuickAddNode? ancestor) {
    if (ancestor == null) {
      return true;
    }
    return chainOfAsset(asset).any((n) => n.key == ancestor.key);
  }

  /// The places, containers and items directly in [node] (top-level places
  /// and anything not put anywhere, at the top).
  ({List<QuickAddNode> nodes, List<Asset> items}) contentsOf(
    QuickAddNode? node,
  ) {
    final nodes = <QuickAddNode>[];
    final items = <Asset>[];
    if (node == null) {
      for (final l in _locations.values) {
        if (l.parentLocationId == null) {
          nodes.add(placeNode(l));
        }
      }
      for (final c in _containers.values) {
        if (c.parentContainerId == null && c.locationId == null) {
          nodes.add(containerNode(c));
        }
      }
      items.addAll(
        assets.where((a) => a.containerId == null && a.locationId == null),
      );
    } else if (node.kind == QuickAddNodeKind.place) {
      for (final l in _locations.values) {
        if (l.parentLocationId == node.id) {
          nodes.add(placeNode(l));
        }
      }
      for (final c in _containers.values) {
        if (c.parentContainerId == null && c.locationId == node.id) {
          nodes.add(containerNode(c));
        }
      }
      items.addAll(
        assets.where((a) => a.containerId == null && a.locationId == node.id),
      );
    } else {
      for (final c in _containers.values) {
        if (c.parentContainerId == node.id) {
          nodes.add(containerNode(c));
        }
      }
      items.addAll(assets.where((a) => a.containerId == node.id));
    }
    nodes.sortBy((n) => n.name.toLowerCase());
    return (nodes: nodes, items: items);
  }

  /// Every item anywhere under [node].
  List<Asset> itemsWithin(QuickAddNode node) =>
      assets.where((a) => assetIsWithin(a, node)).toList(growable: false);

  /// Places and containers called [name], near [focus] first. "Black case
  /// in the bedroom" narrows by the outer names.
  List<QuickAddNode> findNodes(String name, {QuickAddNode? focus}) {
    final command = parseQuickAdd('add x in $name');
    if (command == null || command.targets.isEmpty) {
      return const [];
    }
    final scope = focus == null
        ? const QuickAddScope.home()
        : focus.kind == QuickAddNodeKind.container
        ? QuickAddScope(containerId: focus.id)
        : QuickAddScope(locationId: focus.id);
    var plan = resolver.resolve(command, scope: scope);
    // A name outside where we are still counts.
    if (plan.steps.isEmpty ||
        plan.steps.any((s) => s.status == QuickAddStepStatus.create)) {
      plan = resolver.resolve(command);
    }
    if (plan.steps.isEmpty) {
      return const [];
    }
    final choice = plan.steps.firstWhereOrNull(
      (s) => s.status == QuickAddStepStatus.choose,
    );
    if (choice != null) {
      // Only the innermost name can be asked about here.
      return choice.segment == 0 ? choice.candidates : const [];
    }
    final last = plan.steps.last;
    if (last.status == QuickAddStepStatus.existing) {
      return [last.node!];
    }
    return const [];
  }

  /// Items called [name] (or whose name holds every word of it), near
  /// [focus] first. "Ring in the black case" narrows by where.
  late final Map<String, String> _typeNames = {
    for (final t in pack?.assetTypes ?? const <DomainPackAssetType>[])
      t.id: normalizeQuickAddName(t.name),
  };

  List<Asset> findItems(String name, {QuickAddNode? focus}) {
    final command = parseQuickAdd('add $name');
    if (command == null) {
      return const [];
    }
    var within = <QuickAddNode>[];
    if (command.targets.isNotEmpty) {
      within = findNodes(command.targets.reversed.join(' in '), focus: focus);
      if (within.isEmpty) {
        return const [];
      }
    }
    final wanted = normalizeQuickAddName(command.entries.first.name);
    if (wanted.isEmpty) {
      return const [];
    }

    List<Asset> best(Iterable<Asset> pool) {
      var top = 0.0;
      final scored = <(Asset, double)>[];
      for (final a in pool) {
        var score = quickAddMatchScore(
          wanted,
          normalizeQuickAddName(a.name),
        );
        // "The shoes" finds Red Nikes and Jordans by their type, below any
        // match by name.
        if (score == 0) {
          final type = _typeNames[a.assetTypeId];
          if (type != null) {
            score = quickAddMatchScore(wanted, type) * 0.5;
          }
        }
        if (score > 0) {
          scored.add((a, score));
          if (score > top) {
            top = score;
          }
        }
      }
      return [
        for (final (a, s) in scored)
          if (s == top) a,
      ];
    }

    final pool = within.isEmpty
        ? assets
        : assets.where((a) => within.any((n) => assetIsWithin(a, n)));
    if (focus != null && within.isEmpty) {
      final near = best(pool.where((a) => assetIsWithin(a, focus)));
      if (near.isNotEmpty) {
        return near;
      }
    }
    return best(pool);
  }
}
