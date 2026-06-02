import '../models/query_options.dart';
import 'mssql_join_engine.dart';

/// A **fluent query builder** that wraps [MSSQLJoinEngine] with a strongly-typed,
/// method-chaining API for better IntelliSense and compile-time safety.
///
/// ### Usage
///
/// ```dart
/// final rows = await db.from('orders')
///   .select(['orders.id', 'customers.name', 'orders.total'])
///   .where({'orders.status': 'paid', 'orders.total': gt(100)})
///   .orderBy(['orders.total DESC'])
///   .limit(20)
///   .fetch();
/// ```
///
/// The builder is **immutable** — every method returns a new instance so
/// partial builders can be safely stored and reused:
///
/// ```dart
/// final baseQuery = db.from('orders').select(['orders.id', 'customers.name']);
/// final paidOrders    = baseQuery.where({'orders.status': 'paid'});
/// final pendingOrders = baseQuery.where({'orders.status': 'pending'});
/// ```
final class QueryBuilder {
  final MSSQLJoinEngine _engine;

  final String _from;
  final List<String> _select;
  final Map<String, dynamic>? _where;
  final List<String>? _groupBy;
  final List<String>? _orderBy;
  final Map<String, dynamic>? _having;
  final int? _limit;
  final int? _offset;
  final bool? _debugSql;

  const QueryBuilder._(
    this._engine,
    this._from,
    this._select, {
    Map<String, dynamic>? where,
    List<String>? groupBy,
    List<String>? orderBy,
    Map<String, dynamic>? having,
    int? limit,
    int? offset,
    bool? debugSql,
  })  : _where = where,
        _groupBy = groupBy,
        _orderBy = orderBy,
        _having = having,
        _limit = limit,
        _offset = offset,
        _debugSql = debugSql;

  /// Internal constructor — created by [MSSQLJoinEngine.from].
  factory QueryBuilder._create(MSSQLJoinEngine engine, String from) =>
      QueryBuilder._(engine, from, const []);

  // ──────────────────────────────────────────────────────────────────────────
  // Builder methods
  // ──────────────────────────────────────────────────────────────────────────

  /// Sets the `SELECT` column list.
  QueryBuilder select(List<String> columns) => QueryBuilder._(
        _engine,
        _from,
        List.unmodifiable(columns),
        where: _where,
        groupBy: _groupBy,
        orderBy: _orderBy,
        having: _having,
        limit: _limit,
        offset: _offset,
        debugSql: _debugSql,
      );

  /// Adds columns to the `SELECT` list.
  QueryBuilder addSelect(List<String> columns) =>
      select([..._select, ...columns]);

  /// Sets the `WHERE` conditions.
  QueryBuilder where(Map<String, dynamic> conditions) => QueryBuilder._(
        _engine,
        _from,
        _select,
        where: Map.unmodifiable(conditions),
        groupBy: _groupBy,
        orderBy: _orderBy,
        having: _having,
        limit: _limit,
        offset: _offset,
        debugSql: _debugSql,
      );

  /// Merges additional conditions into the existing `WHERE` map.
  QueryBuilder andWhere(Map<String, dynamic> conditions) {
    final merged = Map<String, dynamic>.from(_where ?? {})..addAll(conditions);
    return where(merged);
  }

  /// Sets the `GROUP BY` column list.
  QueryBuilder groupBy(List<String> columns) => QueryBuilder._(
        _engine,
        _from,
        _select,
        where: _where,
        groupBy: List.unmodifiable(columns),
        orderBy: _orderBy,
        having: _having,
        limit: _limit,
        offset: _offset,
        debugSql: _debugSql,
      );

  /// Sets the `ORDER BY` column list.
  ///
  /// Each entry may include a direction suffix: `'orders.total DESC'`.
  QueryBuilder orderBy(List<String> columns) => QueryBuilder._(
        _engine,
        _from,
        _select,
        where: _where,
        groupBy: _groupBy,
        orderBy: List.unmodifiable(columns),
        having: _having,
        limit: _limit,
        offset: _offset,
        debugSql: _debugSql,
      );

  /// Sets the `HAVING` conditions.
  QueryBuilder having(Map<String, dynamic> conditions) => QueryBuilder._(
        _engine,
        _from,
        _select,
        where: _where,
        groupBy: _groupBy,
        orderBy: _orderBy,
        having: Map.unmodifiable(conditions),
        limit: _limit,
        offset: _offset,
        debugSql: _debugSql,
      );

  /// Sets the maximum number of rows (`TOP n` or `FETCH NEXT n ROWS ONLY`).
  QueryBuilder limit(int n) => QueryBuilder._(
        _engine,
        _from,
        _select,
        where: _where,
        groupBy: _groupBy,
        orderBy: _orderBy,
        having: _having,
        limit: n,
        offset: _offset,
        debugSql: _debugSql,
      );

  /// Sets the number of rows to skip (`OFFSET n ROWS`).
  ///
  /// Requires at least one [orderBy] column (MSSQL constraint).
  QueryBuilder offset(int n) => QueryBuilder._(
        _engine,
        _from,
        _select,
        where: _where,
        groupBy: _groupBy,
        orderBy: _orderBy,
        having: _having,
        limit: _limit,
        offset: n,
        debugSql: _debugSql,
      );

  /// Convenience: applies [limit] and [offset] for 1-based [page] pagination.
  QueryBuilder page(int page, {int pageSize = 25}) {
    if (page < 1) throw ArgumentError.value(page, 'page', 'Must be >= 1');
    return limit(pageSize).offset((page - 1) * pageSize);
  }

  /// Enables or disables SQL debug logging for this query.
  QueryBuilder debug({bool enabled = true}) => QueryBuilder._(
        _engine,
        _from,
        _select,
        where: _where,
        groupBy: _groupBy,
        orderBy: _orderBy,
        having: _having,
        limit: _limit,
        offset: _offset,
        debugSql: enabled,
      );

  // ──────────────────────────────────────────────────────────────────────────
  // Execution methods
  // ──────────────────────────────────────────────────────────────────────────

  /// Executes the query and returns all matching rows.
  Future<List<Map<String, dynamic>>> fetch() => _engine.query(
        select: _select.isEmpty ? ['*'] : _select,
        from: _from,
        where: _where,
        groupBy: _groupBy,
        orderBy: _orderBy,
        having: _having,
        limit: _limit,
        offset: _offset,
        debugSql: _debugSql,
      );

  /// Executes the query and returns the first row, or `null`.
  Future<Map<String, dynamic>?> fetchFirst() => _engine.first(
        select: _select.isEmpty ? ['*'] : _select,
        from: _from,
        where: _where,
        orderBy: _orderBy,
        debugSql: _debugSql,
      );

  /// Returns the count of matching rows.
  Future<int> fetchCount() => _engine.count(
        from: _from,
        where: _where,
        debugSql: _debugSql,
      );

  /// Returns `true` when at least one row matches.
  Future<bool> fetchExists() => _engine.exists(
        from: _from,
        where: _where ?? <String, dynamic>{},
        debugSql: _debugSql,
      );

  /// Returns the SQL that would be generated, without executing it.
  String toSql() => _engine.previewSql(
        select: _select.isEmpty ? ['*'] : _select,
        from: _from,
        where: _where,
        groupBy: _groupBy,
        orderBy: _orderBy,
        having: _having,
        limit: _limit,
        offset: _offset,
      );

  // ──────────────────────────────────────────────────────────────────────────
  // Snapshot
  // ──────────────────────────────────────────────────────────────────────────

  /// Converts the current builder state to a [QueryOptions] object.
  QueryOptions toOptions() => QueryOptions(
        select: _select.isEmpty ? ['*'] : _select,
        from: _from,
        where: _where,
        groupBy: _groupBy,
        orderBy: _orderBy,
        having: _having,
        limit: _limit,
        offset: _offset,
        debugSql: _debugSql ?? false,
      );

  @override
  String toString() => 'QueryBuilder(from: $_from, select: $_select)';
}

// ─── Extension on MSSQLJoinEngine ────────────────────────────────────────────

/// Adds a [from] extension method to [MSSQLJoinEngine] for fluent builder access.
extension QueryBuilderExtension on MSSQLJoinEngine {
  /// Creates a [QueryBuilder] rooted at [tableName].
  ///
  /// ```dart
  /// final rows = await db.from('orders')
  ///   .select(['orders.id', 'customers.name'])
  ///   .where({'orders.status': 'paid'})
  ///   .fetch();
  /// ```
  QueryBuilder from(String tableName) =>
      QueryBuilder._create(this, tableName);
}
