import '../builder/alias_manager.dart';
import '../builder/join_resolver.dart';
import '../builder/sql_builder.dart';
import '../builder/table_extractor.dart';
import '../models/join_node.dart';
import '../models/query_options.dart';

/// A pre-compiled query structure that reuses the BFS JOIN resolution and SQL
/// generation stages across multiple executions with different parameter values.
///
/// ### Why compile?
///
/// For high-throughput workloads where the same *shape* of query (same tables,
/// same columns, same structure) is executed thousands of times per second with
/// only the *values* changing, the full pipeline (table extraction → BFS →
/// SQL generation) can be a bottleneck.
///
/// [CompiledQuery] runs the structural stages once at compile time and stores
/// the result, so execution paths only need to bind new parameter values.
///
/// ### Usage
///
/// ```dart
/// // Compile once at startup
/// final compiled = CompiledQuery.compile(
///   resolver: engine.resolver,
///   options: QueryOptions(
///     select: ['orders.id', 'customers.name'],
///     from: 'orders',
///     where: {'orders.status': 'paid'},  // values are templates
///   ),
/// );
///
/// // Execute many times — skips BFS and SQL gen
/// final rows = await compiled.execute(pool, params: {'@w_0': 'shipped'});
/// ```
final class CompiledQuery {
  /// The resolved, ordered JOIN nodes (frozen at compile time).
  final List<JoinNode> joinNodes;

  /// The SQL template generated at compile time.
  ///
  /// Parameter placeholders (`@w_0`, `@h_1`, …) are stable across executions.
  final String sqlTemplate;

  /// The bound parameter map produced at compile time.
  ///
  /// These can be overridden at execution time.
  final Map<String, dynamic> defaultParams;

  /// The root (FROM) table — recorded for diagnostics.
  final String rootTable;

  /// The [QueryOptions] snapshot used at compile time.
  final QueryOptions sourceOptions;

  /// Timestamp when this compiled query was created.
  final DateTime compiledAt;

  const CompiledQuery._({
    required this.joinNodes,
    required this.sqlTemplate,
    required this.defaultParams,
    required this.rootTable,
    required this.sourceOptions,
    required this.compiledAt,
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Factory
  // ──────────────────────────────────────────────────────────────────────────

  /// Compiles [options] against [resolver] and returns a [CompiledQuery].
  ///
  /// This runs the full structural pipeline (table extraction, BFS, SQL
  /// generation) synchronously and stores the results.
  static CompiledQuery compile({
    required JoinResolver resolver,
    required QueryOptions options,
  }) {
    // Step 1: extract required tables
    final requiredTables = TableExtractor.extract(
      rootTable: options.from,
      select: options.select,
      where: options.where,
      groupBy: options.groupBy,
      having: options.having,
    );

    // Step 2: resolve JOIN chain
    final aliasManager = AliasManager();
    final joinNodes = <JoinNode>[];
    if (requiredTables.isNotEmpty) {
      joinNodes.addAll(resolver.resolve(
        rootTable: options.from,
        requiredTables: requiredTables,
        aliasManager: aliasManager,
      ));
    }

    // Step 3: build SQL
    final (:sql, :params) = SqlBuilder(
      options: options,
      joinNodes: joinNodes,
      rootTable: options.from,
    ).build();

    return CompiledQuery._(
      joinNodes: List.unmodifiable(joinNodes),
      sqlTemplate: sql,
      defaultParams: Map.unmodifiable(params),
      rootTable: options.from,
      sourceOptions: options,
      compiledAt: DateTime.now(),
    );
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Execution helper
  // ──────────────────────────────────────────────────────────────────────────

  /// Returns the SQL template with [overrideParams] merged over
  /// [defaultParams].
  ///
  /// Callers can then pass the returned `(sql, params)` to their pool.
  ({String sql, Map<String, dynamic> params}) buildWithParams([
    Map<String, dynamic>? overrideParams,
  ]) {
    if (overrideParams == null || overrideParams.isEmpty) {
      return (sql: sqlTemplate, params: defaultParams);
    }

    final merged = Map<String, dynamic>.from(defaultParams)
      ..addAll(overrideParams);
    return (sql: sqlTemplate, params: Map.unmodifiable(merged));
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Diagnostics
  // ──────────────────────────────────────────────────────────────────────────

  /// Human-readable summary of the compiled structure.
  String get summary {
    final buf = StringBuffer()
      ..writeln('CompiledQuery for "$rootTable"')
      ..writeln('  Compiled at: $compiledAt')
      ..writeln('  JOIN chain (${joinNodes.length} nodes):');
    for (final n in joinNodes) {
      buf.writeln('    ${n.parentAlias} → ${n.alias} (${n.tableName})');
    }
    buf.writeln('  SQL template:');
    buf.writeln('    ${sqlTemplate.replaceAll('\n', '\n    ')}');
    return buf.toString();
  }

  @override
  String toString() => 'CompiledQuery(root: $rootTable, joins: ${joinNodes.length})';
}
