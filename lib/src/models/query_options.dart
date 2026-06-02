import 'package:meta/meta.dart';

/// Encapsulates every option accepted by [MSSQLJoinEngine.query].
///
/// All fields mirror the equivalent SQL clause, making it straightforward to
/// reason about what SQL will be produced.
///
/// [QueryOptions] is deliberately **immutable** — the engine creates a fresh
/// instance per call and never mutates an existing one.
@immutable
final class QueryOptions {
  // ─── Required ────────────────────────────────────────────────────────

  /// Columns to project in the `SELECT` clause.
  ///
  /// Each entry must be either:
  /// - A qualified column reference: `'tableName.columnName'`
  /// - An aggregate expression: `'SUM(order_items.qty) as total'`
  /// - A bare `*` wildcard (use sparingly): `'orders.*'`
  ///
  /// The builder will bracket-quote simple `table.column` expressions
  /// automatically (`[table].[column]`).  Aggregate expressions are
  /// passed through unchanged.
  final List<String> select;

  /// The primary table for the `FROM` clause.
  ///
  /// This is the root node of the JOIN graph traversal.  All other tables
  /// referenced in [select], [where], [groupBy], or [having] must be
  /// reachable from this table via the relations map provided to the engine.
  final String from;

  // ─── Optional filter / grouping / ordering ───────────────────────────

  /// Conditions for the `WHERE` clause.
  ///
  /// Keys are column references (`'table.column'` or bare `'column'`).
  /// Values may be:
  /// - A plain Dart value → equality (`column = @p`)
  /// - `null`             → `IS NULL`
  /// - [BetweenCondition] → `BETWEEN @start AND @end`
  /// - [LikeCondition]   → `LIKE @p`
  /// - [CompareCondition] → custom operator (`>`, `<`, `<>`, etc.)
  /// - `List<dynamic>`    → `IN (@p0, @p1, ...)`
  /// - [NotNullSentinel]  → `IS NOT NULL`
  final Map<String, dynamic>? where;

  /// Columns for the `GROUP BY` clause.
  ///
  /// Each entry follows the same `'table.column'` convention as [select].
  final List<String>? groupBy;

  /// Columns (and optional direction) for the `ORDER BY` clause.
  ///
  /// Pass direction explicitly: `['customers.city ASC', 'total DESC']`.
  final List<String>? orderBy;

  /// Conditions for the `HAVING` clause (applied after aggregation).
  ///
  /// Same value semantics as [where].
  final Map<String, dynamic>? having;

  // ─── Pagination ──────────────────────────────────────────────────────

  /// Maximum number of rows to return.
  ///
  /// - When [offset] is `null`: translates to `SELECT TOP [limit] …`
  /// - When [offset] is also set: translates to `FETCH NEXT [limit] ROWS ONLY`
  ///   (requires [orderBy] per MSSQL spec).
  final int? limit;

  /// Number of rows to skip (zero-based).
  ///
  /// Translates to `OFFSET [offset] ROWS`.  When combined with [limit] the
  /// full keyset-pagination syntax is emitted:
  /// ```sql
  /// ORDER BY …
  /// OFFSET 20 ROWS
  /// FETCH NEXT 10 ROWS ONLY
  /// ```
  final int? offset;

  // ─── Developer experience ────────────────────────────────────────────

  /// When `true`, the engine prints the generated SQL and its bound
  /// parameters to `stdout` before execution.
  ///
  /// **Do not enable in production.**  Use [MSSQLJoinEngine.previewSql]
  /// for non-executing inspection instead.
  final bool debugSql;

  /// Creates an immutable [QueryOptions] bag.
  const QueryOptions({
    required this.select,
    required this.from,
    this.where,
    this.groupBy,
    this.orderBy,
    this.having,
    this.limit,
    this.offset,
    this.debugSql = false,
  });

  /// Returns a copy with selected fields overridden.
  QueryOptions copyWith({
    List<String>? select,
    String? from,
    Map<String, dynamic>? where,
    List<String>? groupBy,
    List<String>? orderBy,
    Map<String, dynamic>? having,
    int? limit,
    int? offset,
    bool? debugSql,
  }) {
    return QueryOptions(
      select: select ?? this.select,
      from: from ?? this.from,
      where: where ?? this.where,
      groupBy: groupBy ?? this.groupBy,
      orderBy: orderBy ?? this.orderBy,
      having: having ?? this.having,
      limit: limit ?? this.limit,
      offset: offset ?? this.offset,
      debugSql: debugSql ?? this.debugSql,
    );
  }

  @override
  String toString() => 'QueryOptions(from: $from, select: $select)';
}
