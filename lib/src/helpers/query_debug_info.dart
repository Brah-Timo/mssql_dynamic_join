import '../models/join_node.dart';

/// Rich debugging information for a single query execution.
///
/// Produced when [QueryOptions.debugSql] is `true` or when using
/// [QueryResult.debugInfo].  Includes:
///
/// - The generated SQL.
/// - Bound parameter map.
/// - Resolved JOIN path.
/// - Execution time.
/// - Cache hit/miss indicator.
///
/// ### Example output
///
/// ```
/// ══════════════════════════════════════════════════════════════
/// MSSQL DYNAMIC JOIN — Query Debug Report
/// ══════════════════════════════════════════════════════════════
///
/// JOIN PATH:
///   orders → order_items → products → categories
///
/// CACHE: MISS
///
/// SQL:
///   SELECT [customers].[city], COUNT(*) AS cnt
///   FROM [orders]
///   INNER JOIN [customers] AS [customers]
///       ON [orders].[customer_id] = [customers].[id]
///   GROUP BY [customers].[city]
///
/// PARAMETERS:
///   (none)
///
/// EXECUTION: 14 ms
/// ══════════════════════════════════════════════════════════════
/// ```
final class QueryDebugInfo {
  /// The generated SQL statement.
  final String sql;

  /// The bound parameter map (`@name → value`).
  final Map<String, dynamic> params;

  /// The resolved JOIN chain, in order.
  final List<JoinNode> joinNodes;

  /// Total round-trip execution time (including pool acquisition).
  final Duration executionTime;

  /// Whether the JOIN path was served from cache.
  final bool cacheHit;

  /// The root (FROM) table.
  final String rootTable;

  /// Number of rows returned.
  final int rowCount;

  /// Creates a [QueryDebugInfo].
  const QueryDebugInfo({
    required this.sql,
    required this.params,
    required this.joinNodes,
    required this.executionTime,
    required this.cacheHit,
    required this.rootTable,
    required this.rowCount,
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Formatting
  // ──────────────────────────────────────────────────────────────────────────

  /// Human-readable debug report.
  String get report {
    const line = '══════════════════════════════════════════════════════════════';
    final buf = StringBuffer()
      ..writeln(line)
      ..writeln('MSSQL DYNAMIC JOIN — Query Debug Report')
      ..writeln(line)
      ..writeln();

    // JOIN path
    buf.writeln('JOIN PATH:');
    if (joinNodes.isEmpty) {
      buf.writeln('  $rootTable (no JOINs required)');
    } else {
      final chain = [rootTable, ...joinNodes.map((JoinNode n) => n.alias)];
      buf.writeln('  ${chain.join(' → ')}');
    }
    buf.writeln();

    // Cache
    buf.writeln('CACHE: ${cacheHit ? 'HIT' : 'MISS'}');
    buf.writeln();

    // SQL
    buf.writeln('SQL:');
    for (final line2 in sql.split('\n')) {
      buf.writeln('  $line2');
    }
    buf.writeln();

    // Parameters
    buf.writeln('PARAMETERS:');
    if (params.isEmpty) {
      buf.writeln('  (none)');
    } else {
      for (final e in params.entries) {
        buf.writeln('  ${e.key} = ${e.value}');
      }
    }
    buf.writeln();

    // Execution
    buf.writeln('EXECUTION: ${executionTime.inMilliseconds} ms');
    buf.writeln('ROWS: $rowCount');
    buf.writeln(line);

    return buf.toString();
  }

  @override
  String toString() => report;
}
