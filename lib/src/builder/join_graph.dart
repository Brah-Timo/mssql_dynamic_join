import '../models/relation.dart';

/// An in-memory directed multigraph that encodes every declared table
/// relation.
///
/// ### Graph model
///
/// - **Nodes** — database table names (`String`).
/// - **Edges** — [Relation] objects, each carrying the foreign-key pair and
///   the [JoinType].
/// - **Direction** — edges are directed from the **source** table to the
///   [Relation.targetTable].  An undirected lookup is also supported via
///   [getEdgesTo], which traverses the reverse map built at [build] time.
///
/// The graph is built **once** at engine initialization and remains
/// immutable for the lifetime of the engine.
///
/// ### Bidirectional relations
///
/// When [build] is called with `autoReverseRelations: true` (the default),
/// every declared relation `A → B` automatically generates a reverse edge
/// `B → A`, allowing the resolver to find paths in both directions without
/// requiring duplicate relation definitions.
///
/// ### Example
///
/// Given the relations map:
/// ```dart
/// {
///   'orders': {
///     'customer': Relation('customers', 'customer_id', 'id'),
///     'items':    Relation('order_items', 'order_id', 'order_id'),
///   },
///   'order_items': {
///     'product': Relation('products', 'product_id', 'id'),
///   },
/// }
/// ```
/// The graph contains directed edges:
/// - `orders → customers`
/// - `orders → order_items`
/// - `order_items → products`
///
/// With `autoReverseRelations: true`, the engine additionally adds:
/// - `customers → orders`
/// - `order_items → orders`
/// - `products → order_items`
///
/// [JoinResolver] then uses BFS on this graph to find the shortest join
/// path from any root table to any set of required tables.
final class JoinGraph {
  // adjacency list: source table → list of (logicalAlias, Relation) pairs
  final Map<String, List<_Edge>> _outgoing = {};

  // reverse adjacency list: target table → list of (logicalAlias, Relation, sourceTable) triples
  final Map<String, List<_ReverseEdge>> _incoming = {};

  /// Whether [build] has been called at least once.
  bool _built = false;

  /// Whether this graph was built with automatic reverse relations.
  bool _hasAutoReverseRelations = false;

  /// Constructs the graph from the user-supplied relations map.
  ///
  /// Must be called exactly once before any resolver queries.
  /// Calling [build] again resets and rebuilds the entire graph.
  ///
  /// - [relations]             — the user-defined relation map.
  /// - [autoReverseRelations]  — when `true` (default), every declared
  ///   relation `A → B` automatically adds a reverse relation `B → A`
  ///   (using swapped keys).  This enables bidirectional path resolution
  ///   without duplicate relation definitions.
  void build(
    Map<String, Map<String, Relation>> relations, {
    bool autoReverseRelations = true,
  }) {
    _outgoing.clear();
    _incoming.clear();
    _hasAutoReverseRelations = autoReverseRelations;

    for (final sourceTable in relations.keys) {
      _outgoing.putIfAbsent(sourceTable, () => []);

      final aliases = relations[sourceTable]!;
      for (final logicalAlias in aliases.keys) {
        final rel = aliases[logicalAlias]!;
        final target = rel.targetTable;

        // Forward edge
        _addEdge(sourceTable, logicalAlias, rel);

        // Auto-reverse: add B → A edge
        if (autoReverseRelations) {
          final reverseRel = Relation(
            sourceTable,
            rel.referencedKey,  // FK in source = now local in target
            rel.foreignKey,     // PK in source = now referenced in target
            joinType: rel.joinType,
            priority: rel.priority,
          );
          // Only add if the reverse edge doesn't already exist explicitly
          final reverseLogicalAlias = '_rev_${logicalAlias}_$sourceTable';
          _addEdge(target, reverseLogicalAlias, reverseRel);
        }
      }
    }

    _built = true;
  }

  // ─────────────────────────────────────────────────────────────────────
  // Internal edge registration
  // ─────────────────────────────────────────────────────────────────────

  void _addEdge(String sourceTable, String logicalAlias, Relation rel) {
    final target = rel.targetTable;

    // Ensure source node exists
    _outgoing.putIfAbsent(sourceTable, () => []);
    // Ensure target node exists
    _outgoing.putIfAbsent(target, () => []);

    // Forward edge
    _outgoing[sourceTable]!.add(_Edge(logicalAlias, rel));

    // Reverse edge (for incoming lookups)
    _incoming.putIfAbsent(target, () => []);
    _incoming[target]!.add(_ReverseEdge(logicalAlias, rel, sourceTable));
  }

  // ─────────────────────────────────────────────────────────────────────
  // Public accessors
  // ─────────────────────────────────────────────────────────────────────

  /// Returns all outgoing edges from [sourceTable].
  ///
  /// Each edge is a `(logicalAlias, Relation)` pair.  Returns an empty
  /// list when [sourceTable] has no registered outgoing relations.
  List<_Edge> getEdgesFrom(String sourceTable) {
    _assertBuilt();
    return List.unmodifiable(_outgoing[sourceTable] ?? const []);
  }

  /// Returns all incoming edges (reverse-direction) into [targetTable].
  ///
  /// Useful when [JoinResolver] needs to approach a target from multiple
  /// potential parents.
  List<_ReverseEdge> getEdgesTo(String targetTable) {
    _assertBuilt();
    return List.unmodifiable(_incoming[targetTable] ?? const []);
  }

  /// Returns `true` if a **direct** (single-hop) edge exists from
  /// [sourceTable] to [targetTable].
  bool hasDirectRelation(String sourceTable, String targetTable) {
    _assertBuilt();
    return (_outgoing[sourceTable] ?? [])
        .any((e) => e.relation.targetTable == targetTable);
  }

  /// Finds the [Relation] for a direct edge from [sourceTable] to
  /// [targetTable], or `null` if no direct edge exists.
  ///
  /// When multiple logical aliases point to the same target (rare but
  /// valid), the first registered one is returned.
  Relation? directRelation(String sourceTable, String targetTable) {
    _assertBuilt();
    final edges = _outgoing[sourceTable] ?? [];
    for (final e in edges) {
      if (e.relation.targetTable == targetTable) return e.relation;
    }
    return null;
  }

  /// Returns all edges from [sourceTable] that lead to [targetTable].
  ///
  /// Unlike [directRelation], this returns **all** matching edges —
  /// useful for ambiguous-path detection when multiple aliases point to
  /// the same table.
  List<_Edge> allEdgesTo(String sourceTable, String targetTable) {
    _assertBuilt();
    return (_outgoing[sourceTable] ?? [])
        .where((e) => e.relation.targetTable == targetTable)
        .toList();
  }

  /// All table names registered in the graph (both source and target).
  Set<String> get allTables {
    _assertBuilt();
    return Set.unmodifiable(_outgoing.keys.toSet());
  }

  /// `true` after [build] has been called at least once.
  bool get isBuilt => _built;

  /// `true` when this graph was built with `autoReverseRelations: true`.
  bool get hasAutoReverseRelations => _hasAutoReverseRelations;

  void _assertBuilt() {
    if (!_built) {
      throw StateError(
        'JoinGraph.build() must be called before any query operation.',
      );
    }
  }
}

// ─── Internal edge types ─────────────────────────────────────────────────────

/// A directed outgoing edge in [JoinGraph].
final class _Edge {
  final String logicalAlias;
  final Relation relation;
  const _Edge(this.logicalAlias, this.relation);
}

/// A directed incoming (reverse) edge in [JoinGraph].
final class _ReverseEdge {
  final String logicalAlias;
  final Relation relation;
  final String sourceTable;
  const _ReverseEdge(this.logicalAlias, this.relation, this.sourceTable);
}
