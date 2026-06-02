import '../helpers/query_debug_info.dart';

/// The result returned by every [MSSQLJoinEngine] query method.
///
/// Wraps the raw `List<Map<String, dynamic>>` rows together with metadata
/// that is useful for debugging and pagination.
final class QueryResult {
  /// The data rows returned by the query.
  ///
  /// Each map uses column names (or aliases) as keys, exactly as returned
  /// by the underlying MSSQL driver.
  final List<Map<String, dynamic>> rows;

  /// The SQL statement that was executed (always populated).
  final String executedSql;

  /// The named parameters that were bound to [executedSql].
  final Map<String, dynamic> boundParams;

  /// Wall-clock time from query submission to first-row received.
  final Duration executionTime;

  /// Optional rich debug information (populated when `debugSql: true`).
  ///
  /// Contains the JOIN path, cache status, execution time, and a formatted
  /// debug report string.
  final QueryDebugInfo? debugInfo;

  /// Creates a [QueryResult].
  const QueryResult({
    required this.rows,
    required this.executedSql,
    required this.boundParams,
    required this.executionTime,
    this.debugInfo,
  });

  /// Convenience: total number of rows returned.
  int get rowCount => rows.length;

  /// Convenience: `true` when [rows] is empty.
  bool get isEmpty => rows.isEmpty;

  /// Convenience: `true` when [rows] is not empty.
  bool get isNotEmpty => rows.isNotEmpty;

  /// Returns the first row, or `null` if [rows] is empty.
  Map<String, dynamic>? get firstOrNull =>
      rows.isEmpty ? null : rows.first;

  /// Provides a concise debug summary.
  @override
  String toString() =>
      'QueryResult(rows: $rowCount, duration: ${executionTime.inMilliseconds}ms)';
}
