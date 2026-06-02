import 'dart:async';

import '../builder/alias_manager.dart';
import '../builder/join_path_cache.dart';
import '../builder/join_resolver.dart';
import '../builder/sql_builder.dart';
import '../builder/table_extractor.dart';
import '../connection/connection_pool.dart';
import '../helpers/query_debug_info.dart';
import '../helpers/sql_logger.dart';
import '../models/join_node.dart';
import '../models/query_options.dart';
import '../models/query_result.dart';

/// Coordinates the full lifecycle of a single query:
///
/// 1. Extract required tables from [QueryOptions].
/// 2. Resolve the JOIN chain via [JoinResolver] (with optional cache).
/// 3. Build the SQL string via [SqlBuilder].
/// 4. Optionally log the SQL (debug mode).
/// 5. Execute against the pool and return a [QueryResult].
///
/// [QueryExecutor] is stateless and creates fresh [AliasManager] instances
/// per call, so it is safe to share across concurrent queries.
final class QueryExecutor {
  final JoinResolver _resolver;
  final ConnectionPool? _pool;
  final JoinPathCache? _cache;

  /// Creates a [QueryExecutor].
  ///
  /// - [pool] may be `null` when used in preview-only mode (no DB execution).
  /// - [cache] is optional; when provided, cache hit/miss info is included
  ///   in [QueryDebugInfo] and the [QueryResult].
  const QueryExecutor({
    required JoinResolver resolver,
    required ConnectionPool? pool,
    JoinPathCache? cache,
  })  : _resolver = resolver,
        _pool = pool,
        _cache = cache;

  // ─────────────────────────────────────────────────────────────────────
  // Public interface
  // ─────────────────────────────────────────────────────────────────────

  /// Executes the full query pipeline for [options].
  ///
  /// Returns a [QueryResult] containing the rows and execution metadata.
  ///
  /// Throws:
  /// - [JoinResolutionError] — when a referenced table is unreachable.
  /// - [QueryBuildError]     — when [options] are semantically invalid.
  /// - [ConnectionError]     — when the database is unreachable.
  /// - [PoolExhaustedError]  — when all connections are busy.
  Future<QueryResult> execute(QueryOptions options) async {
    final pool = _pool;
    if (pool == null) {
      throw StateError(
        'QueryExecutor was created in preview-only mode (pool is null). '
        'Call MSSQLJoinEngine.initialize() before executing queries.',
      );
    }

    // ── Step 1: extract required tables ──────────────────────────────
    final requiredTables = TableExtractor.extract(
      rootTable: options.from,
      select: options.select,
      where: options.where,
      groupBy: options.groupBy,
      having: options.having,
    );

    // ── Step 2: resolve the JOIN chain (with cache tracking) ──────────
    final aliasManager = AliasManager();
    final hitsBefore = _cache?.hits ?? 0;

    final joinNodes = <JoinNode>[];
    if (requiredTables.isNotEmpty) {
      joinNodes.addAll(_resolver.resolve(
        rootTable: options.from,
        requiredTables: requiredTables,
        aliasManager: aliasManager,
      ));
    } else {
      // Still register root alias
      aliasManager.register(options.from);
    }

    final cacheHit = (_cache?.hits ?? 0) > hitsBefore;

    // ── Step 3: build SQL ─────────────────────────────────────────────
    final (:sql, :params) = SqlBuilder(
      options: options,
      joinNodes: joinNodes,
      rootTable: options.from,
    ).build();

    // ── Step 4: log (debug) ───────────────────────────────────────────
    if (options.debugSql) {
      SqlLogger.logQuery(sql: sql, params: params);
    }

    // ── Step 5: execute ───────────────────────────────────────────────
    final stopwatch = Stopwatch()..start();

    final rows = await pool.withConnection(
      (adapter) => adapter.execute(sql, params),
    );

    stopwatch.stop();

    // ── Step 6: build debug info if requested ─────────────────────────
    QueryDebugInfo? debugInfo;
    if (options.debugSql) {
      debugInfo = QueryDebugInfo(
        sql: sql,
        params: params,
        joinNodes: joinNodes,
        executionTime: stopwatch.elapsed,
        cacheHit: cacheHit,
        rootTable: options.from,
        rowCount: rows.length,
      );
    }

    return QueryResult(
      rows: rows,
      executedSql: sql,
      boundParams: params,
      executionTime: stopwatch.elapsed,
      debugInfo: debugInfo,
    );
  }

  /// Previews the SQL that would be generated for [options] **without**
  /// executing it or touching the database.
  ///
  /// Returns the raw SQL string.
  String preview(QueryOptions options) {
    final requiredTables = TableExtractor.extract(
      rootTable: options.from,
      select: options.select,
      where: options.where,
      groupBy: options.groupBy,
      having: options.having,
    );

    final aliasManager = AliasManager();
    final joinNodes = <JoinNode>[];
    if (requiredTables.isNotEmpty) {
      joinNodes.addAll(_resolver.resolve(
        rootTable: options.from,
        requiredTables: requiredTables,
        aliasManager: aliasManager,
      ));
    }

    final (:sql, :params) = SqlBuilder(
      options: options,
      joinNodes: joinNodes,
      rootTable: options.from,
    ).build();

    // Suppress unused variable hint
    assert(params.length >= 0);
    return sql;
  }
}
