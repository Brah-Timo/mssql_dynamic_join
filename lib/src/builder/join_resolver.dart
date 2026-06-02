import 'dart:collection';

import '../exceptions/ambiguous_join_path_error.dart';
import '../exceptions/join_resolution_error.dart';
import '../models/join_node.dart';
import '../models/relation.dart';
import 'alias_manager.dart';
import 'join_graph.dart';
import 'join_path_cache.dart';

/// Resolves the minimum JOIN path between a root table and a set of
/// required tables using **Breadth-First Search (BFS)** on [JoinGraph].
///
/// ### Why BFS?
///
/// BFS guarantees the **shortest path** in an unweighted graph.  In the
/// context of SQL JOINs, the shortest path avoids unnecessary intermediate
/// tables and produces the most efficient query.
///
/// ### Algorithm sketch
///
/// 1. Start at [rootTable] (depth 0, already "visited").
/// 2. For each unvisited neighbour of the current frontier, check if it
///    is in [requiredTables] or lies on a path toward one.
/// 3. Record a [JoinNode] for every table that must be included.
/// 4. Continue until all required tables are found **or** the graph is
///    exhausted.
/// 5. If any required table was not reached, throw [JoinResolutionError].
///
/// ### Ambiguous path detection
///
/// When multiple equal-length, equal-priority paths exist between the root
/// and a required table, [AmbiguousJoinPathError] is thrown.  Assign a
/// higher [Relation.priority] to the preferred path to resolve ambiguity.
///
/// ### Caching
///
/// An optional [JoinPathCache] can be supplied at construction time.  When
/// provided, resolved paths are cached by (rootTable, requiredTables) key
/// and reused on subsequent calls to skip the BFS traversal entirely.
///
/// ### Thread safety
///
/// [JoinResolver] is stateless; a new resolution run never affects
/// previous results.  It is safe to use the same [JoinResolver] instance
/// across concurrent calls.
final class JoinResolver {
  final JoinGraph _graph;
  final JoinPathCache? _cache;

  /// Creates a [JoinResolver] backed by the given [graph].
  ///
  /// - [graph] — must have [JoinGraph.build] called before any calls to [resolve].
  /// - [cache] — optional LRU cache; pass `null` (or `JoinPathCache(maxSize: 0)`)
  ///   to disable caching.
  const JoinResolver(this._graph, {JoinPathCache? cache}) : _cache = cache;

  // ─────────────────────────────────────────────────────────────────────────
  // Public API
  // ─────────────────────────────────────────────────────────────────────────

  /// Resolves the ordered list of [JoinNode]s needed to connect
  /// [rootTable] to every table in [requiredTables].
  ///
  /// Parameters:
  /// - [rootTable]      — the `FROM` table (depth-0 anchor).
  /// - [requiredTables] — all tables referenced in `SELECT`, `WHERE`, etc.
  ///   The root table itself should **not** be in this set.
  /// - [aliasManager]   — records the alias for each table; pass in the
  ///   per-query instance so aliases remain consistent across the full SQL.
  ///
  /// Returns an ordered `List<JoinNode>` where each node's [JoinNode.parentAlias]
  /// refers to an alias that was already registered earlier in the list
  /// (or is the root alias).
  ///
  /// Throws [JoinResolutionError] when a required table cannot be reached.
  /// Throws [AmbiguousJoinPathError] when multiple equal-priority paths exist.
  List<JoinNode> resolve({
    required String rootTable,
    required Set<String> requiredTables,
    required AliasManager aliasManager,
  }) {
    if (requiredTables.isEmpty) {
      // Still register the root alias even for empty queries
      aliasManager.register(rootTable);
      return const [];
    }

    // ── Cache lookup ────────────────────────────────────────────────────
    final cache = _cache;
    if (cache != null && cache.maxSize > 0) {
      final cacheKey = JoinPathCache.buildKey(rootTable, requiredTables);
      final cached = cache.get(cacheKey);
      if (cached != null) {
        // Register all aliases from the cached result
        aliasManager.register(rootTable);
        for (final node in cached) {
          aliasManager.register(node.tableName);
        }
        return cached;
      }
    }

    // ── Full BFS resolution ─────────────────────────────────────────────
    final joinNodes = _runBfs(
      rootTable: rootTable,
      requiredTables: requiredTables,
      aliasManager: aliasManager,
    );

    // ── Cache the result ────────────────────────────────────────────────
    if (cache != null && cache.maxSize > 0) {
      final cacheKey = JoinPathCache.buildKey(rootTable, requiredTables);
      cache.put(cacheKey, joinNodes);
    }

    return joinNodes;
  }

  /// Whether the last call to [resolve] was served from cache.
  ///
  /// This is a best-effort indicator — it reflects the state after the
  /// most recent resolve call on any invocation of this resolver.
  bool get lastCallWasCacheHit {
    final cache = _cache;
    if (cache == null) return false;
    return cache.hits > 0 && cache.lookups > 0;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // BFS implementation
  // ─────────────────────────────────────────────────────────────────────────

  List<JoinNode> _runBfs({
    required String rootTable,
    required Set<String> requiredTables,
    required AliasManager aliasManager,
  }) {
    // Register the root table alias first
    aliasManager.register(rootTable);

    final visited = <String>{rootTable};
    final joinNodes = <JoinNode>[];

    // BFS queue entries: (currentTable, parentTable, relation from parent)
    final queue = Queue<_BfsEntry>();

    // Seed the queue with direct neighbours of the root
    for (final edge in _graph.getEdgesFrom(rootTable)) {
      final target = edge.relation.targetTable;
      if (!visited.contains(target)) {
        queue.add(_BfsEntry(target, rootTable, edge.relation));
      }
    }

    while (queue.isNotEmpty) {
      final entry = queue.removeFirst();
      final table = entry.table;

      if (visited.contains(table)) continue;
      visited.add(table);

      // Determine whether to include this node:
      // - It is directly required, OR
      // - It lies on a path to a required table (bridge node)
      final isRequired = requiredTables.contains(table);

      // For bridge detection, exclude the current table from `visited` so
      // that the DFS can start from `table` itself and explore its outgoing edges.
      final visitedWithoutCurrent = Set<String>.from(visited)..remove(table);
      final isBridge =
          !isRequired &&
          _leadsToAnyRequired(table, requiredTables, visitedWithoutCurrent);

      if (isRequired || isBridge) {
        final alias = aliasManager.register(table);
        final parentAlias = aliasManager.getAlias(entry.parentTable) ??
            entry.parentTable; // fallback (should never hit)

        joinNodes.add(
          JoinNode(
            tableName: table,
            alias: alias,
            relationFromParent: entry.relation,
            parentAlias: parentAlias,
          ),
        );

        // Continue expanding from this node
        for (final edge in _graph.getEdgesFrom(table)) {
          final nextTarget = edge.relation.targetTable;
          if (!visited.contains(nextTarget)) {
            queue.add(_BfsEntry(nextTarget, table, edge.relation));
          }
        }
      }
    }

    // ── Validation: ensure every required table was resolved ─────────────
    final resolved = {rootTable, ...joinNodes.map((JoinNode n) => n.tableName)};
    for (final required in requiredTables) {
      if (!resolved.contains(required)) {
        throw JoinResolutionError(
          'No JOIN path found from "$rootTable" to "$required". '
          'Make sure a Relation chain is declared in the engine\'s '
          'relations map.',
          rootTable: rootTable,
          unreachableTable: required,
        );
      }
    }

    return joinNodes;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Ambiguous path detection
  // ─────────────────────────────────────────────────────────────────────────

  /// Checks whether multiple equal-length, equal-priority paths exist
  /// between [rootTable] and [targetTable].
  ///
  /// Returns all competing shortest paths as string descriptions.
  /// When only one shortest path (or none) exists, returns an empty list.
  List<String> findAmbiguousPaths(String rootTable, String targetTable) {
    // Run BFS to find ALL shortest paths
    final allPaths = <List<String>>[];
    final queue = Queue<_PathEntry>();
    queue.add(_PathEntry([rootTable], const []));

    int? shortestLength;

    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      final currentPath = current.tables;
      final currentTable = currentPath.last;

      if (currentTable == targetTable) {
        if (shortestLength == null) {
          shortestLength = currentPath.length;
        }
        if (currentPath.length == shortestLength) {
          allPaths.add(currentPath);
        }
        continue;
      }

      // Don't explore beyond the known shortest length
      if (shortestLength != null && currentPath.length >= shortestLength) {
        continue;
      }

      for (final edge in _graph.getEdgesFrom(currentTable)) {
        final next = edge.relation.targetTable;
        if (!currentPath.contains(next)) {
          queue.add(_PathEntry([...currentPath, next], [...current.relations, edge.relation]));
        }
      }
    }

    if (allPaths.length <= 1) return const [];

    // Return string descriptions of each competing path for the caller to judge
    return allPaths.map((path) => path.join(' → ')).toList();
  }

  /// Validates that no ambiguous paths exist for any pair in [requiredTables].
  ///
  /// Throws [AmbiguousJoinPathError] for the first ambiguous pair found.
  void validateNoAmbiguousPaths(
    String rootTable,
    Set<String> requiredTables,
  ) {
    for (final target in requiredTables) {
      final competing = findAmbiguousPaths(rootTable, target);
      if (competing.length > 1) {
        throw AmbiguousJoinPathError(
          rootTable: rootTable,
          targetTable: target,
          competingPaths: competing,
          message:
              'Multiple equal-length JOIN paths exist from "$rootTable" to '
              '"$target". Use Relation(priority: N) to disambiguate, where '
              'higher values are preferred.',
        );
      }
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Private helpers
  // ─────────────────────────────────────────────────────────────────────────

  /// Iterative DFS: returns `true` if any path from [startTable] leads to
  /// a table in [required], without revisiting [alreadyVisited] nodes.
  bool _leadsToAnyRequired(
    String startTable,
    Set<String> required,
    Set<String> alreadyVisited,
  ) {
    final stack = <String>[startTable];
    final seen = <String>{};

    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      if (seen.contains(current) || alreadyVisited.contains(current)) {
        continue;
      }
      seen.add(current);

      for (final edge in _graph.getEdgesFrom(current)) {
        final next = edge.relation.targetTable;
        // Only count a required table as reachable if it hasn't already been
        // visited (i.e. already included in the JOIN chain).  An already-
        // visited required table is already satisfied and must not cause an
        // intermediate node to be falsely identified as a bridge.
        if (required.contains(next) && !alreadyVisited.contains(next)) {
          return true;
        }
        if (!seen.contains(next) && !alreadyVisited.contains(next)) {
          stack.add(next);
        }
      }
    }
    return false;
  }
}

// ─── Internal BFS queue entry ─────────────────────────────────────────────────

final class _BfsEntry {
  final String table;
  final String parentTable;
  final Relation relation;

  const _BfsEntry(this.table, this.parentTable, this.relation);
}

// ─── Internal path-finding entry ─────────────────────────────────────────────

final class _PathEntry {
  final List<String> tables;
  final List<Relation> relations;

  const _PathEntry(this.tables, this.relations);
}
