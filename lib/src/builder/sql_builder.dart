import '../exceptions/query_build_error.dart';
import '../helpers/condition_builder.dart';
import '../models/join_node.dart';
import '../models/query_options.dart';

/// Constructs a fully-formed, parameterized T-SQL `SELECT` statement from
/// a [QueryOptions] bag and a resolved list of [JoinNode]s.
///
/// ### Generated SQL structure
///
/// ```
/// SELECT [TOP n] <columns>
/// FROM [rootTable]
/// [INNER|LEFT|… JOIN <table> AS <alias> ON …]
/// [WHERE <conditions>]
/// [GROUP BY <columns>]
/// [HAVING <conditions>]
/// [ORDER BY <columns>]
/// [OFFSET n ROWS [FETCH NEXT n ROWS ONLY]]
/// ```
///
/// All identifiers (table and column names) are enclosed in square brackets
/// to handle reserved words and non-ASCII names.
///
/// All user-supplied values are replaced by named parameters
/// (`@w_0`, `@h_1`, …) to prevent SQL injection.
///
/// ### Usage
///
/// ```dart
/// final result = SqlBuilder(
///   options: options,
///   joinNodes: joinNodes,
///   rootTable: 'orders',
/// ).build();
///
/// final sql    = result.sql;
/// final params = result.params;
/// ```
final class SqlBuilder {
  final QueryOptions _options;
  final List<JoinNode> _joinNodes;
  final String _rootTable;

  /// Creates an [SqlBuilder].
  ///
  /// - [options]   — the full query specification.
  /// - [joinNodes] — the ordered JOIN chain from [JoinResolver].
  /// - [rootTable] — the `FROM` table (same as [QueryOptions.from]).
  SqlBuilder({
    required QueryOptions options,
    required List<JoinNode> joinNodes,
    required String rootTable,
  })  : _options = options,
        _joinNodes = joinNodes,
        _rootTable = rootTable;

  /// Builds the SQL string and the bound parameter map.
  ///
  /// Returns a record `({String sql, Map<String,dynamic> params})`.
  ///
  /// Throws [QueryBuildError] when the options are semantically invalid
  /// (e.g. `offset` without `orderBy`).
  ({String sql, Map<String, dynamic> params}) build() {
    _validate();

    final buf = StringBuffer();
    final params = <String, dynamic>{};

    _writeSelect(buf);
    _writeFrom(buf);
    _writeJoins(buf);
    _writeWhere(buf, params);
    _writeGroupBy(buf);
    _writeHaving(buf, params);
    _writeOrderBy(buf);
    _writePagination(buf);

    return (sql: buf.toString().trim(), params: params);
  }

  // ─────────────────────────────────────────────────────────────────────
  // Clause writers
  // ─────────────────────────────────────────────────────────────────────

  void _writeSelect(StringBuffer buf) {
    buf.write('SELECT ');

    // TOP n (only when offset is not used — MSSQL requires OFFSET/FETCH for
    // proper keyset pagination when offset is specified)
    if (_options.limit != null && _options.offset == null) {
      buf.write('TOP ${_options.limit} ');
    }

    final columns = _options.select
        .map(_qualifySelectExpression)
        .join(',\n       ');

    buf.writeln(columns);
  }

  void _writeFrom(StringBuffer buf) {
    buf.writeln('FROM [$_rootTable]');
  }

  void _writeJoins(StringBuffer buf) {
    for (final node in _joinNodes) {
      final clause = node.toJoinClause();
      if (clause.isNotEmpty) {
        buf.writeln(clause);
      }
    }
  }

  void _writeWhere(StringBuffer buf, Map<String, dynamic> params) {
    final where = _options.where;
    if (where == null || where.isEmpty) return;

    final (clause, whereParams) = ConditionBuilder.build(
      conditions: where,
      paramPrefix: 'w',
    );
    buf.writeln('WHERE $clause');
    params.addAll(whereParams);
  }

  void _writeGroupBy(StringBuffer buf) {
    final groupBy = _options.groupBy;
    if (groupBy == null || groupBy.isEmpty) return;

    final cols = groupBy.map(_qualifyColumnRef).join(', ');
    buf.writeln('GROUP BY $cols');
  }

  void _writeHaving(StringBuffer buf, Map<String, dynamic> params) {
    final having = _options.having;
    if (having == null || having.isEmpty) return;

    final (clause, havingParams) = ConditionBuilder.build(
      conditions: having,
      paramPrefix: 'h',
    );
    buf.writeln('HAVING $clause');
    params.addAll(havingParams);
  }

  void _writeOrderBy(StringBuffer buf) {
    final orderBy = _options.orderBy;
    if (orderBy == null || orderBy.isEmpty) return;

    // Each entry may already contain direction: 'customers.city ASC'
    // We bracket-quote the column part but leave keywords (ASC/DESC) alone.
    final parts = orderBy.map(_qualifyOrderExpression).join(', ');
    buf.writeln('ORDER BY $parts');
  }

  void _writePagination(StringBuffer buf) {
    if (_options.offset == null) return;

    buf.writeln('OFFSET ${_options.offset} ROWS');
    if (_options.limit != null) {
      buf.writeln('FETCH NEXT ${_options.limit} ROWS ONLY');
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // Column / expression helpers
  // ─────────────────────────────────────────────────────────────────────

  /// Qualifies a SELECT list expression.
  ///
  /// - Aggregate / expression strings containing `(` or ` AS ` are kept
  ///   verbatim.
  /// - `table.column` → `[table].[column]`
  /// - Bare `column`  → `[$_rootTable].[column]`
  String _qualifySelectExpression(String expr) {
    if (_isPassThrough(expr)) return expr;
    return _qualifyColumnRef(expr);
  }

  /// Qualifies a plain column reference.
  ///
  /// - `table.column` → `[table].[column]`
  /// - Bare `column`  → `[$_rootTable].[column]`
  String _qualifyColumnRef(String col) {
    // Strip leading/trailing whitespace
    final trimmed = col.trim();

    if (trimmed.contains('.')) {
      final dotIdx = trimmed.indexOf('.');
      final table = trimmed.substring(0, dotIdx).trim();
      final column = trimmed.substring(dotIdx + 1).trim();

      // Handle wildcard: orders.* → [orders].*
      if (column == '*') return '[$table].*';

      return '[$table].[$column]';
    }

    if (trimmed == '*') return '*';
    return '[$_rootTable].[$trimmed]';
  }

  /// Qualifies an ORDER BY expression that may include `ASC` or `DESC`.
  ///
  /// `customers.city DESC` → `[customers].[city] DESC`
  String _qualifyOrderExpression(String expr) {
    final upper = expr.trim().toUpperCase();
    String direction = '';
    String colPart = expr.trim();

    if (upper.endsWith(' DESC')) {
      direction = ' DESC';
      colPart = expr.trim().substring(0, expr.trim().length - 5).trim();
    } else if (upper.endsWith(' ASC')) {
      direction = ' ASC';
      colPart = expr.trim().substring(0, expr.trim().length - 4).trim();
    }

    return '${_qualifyColumnRef(colPart)}$direction';
  }

  /// Returns `true` for expressions that must not be bracket-quoted:
  /// aggregates, expressions with `(`, aliased expressions with `AS`.
  bool _isPassThrough(String expr) {
    final upper = expr.trim().toUpperCase();
    return upper.contains('(') ||
        upper.contains(' AS ') ||
        upper == '*';
  }

  // ─────────────────────────────────────────────────────────────────────
  // Validation
  // ─────────────────────────────────────────────────────────────────────

  void _validate() {
    if (_options.select.isEmpty) {
      throw const QueryBuildError(
        'select list must not be empty.',
        field: 'select',
      );
    }

    if (_options.offset != null &&
        (_options.orderBy == null || _options.orderBy!.isEmpty)) {
      throw const QueryBuildError(
        'MSSQL requires ORDER BY when using OFFSET / FETCH NEXT pagination. '
        'Add at least one column to QueryOptions.orderBy.',
        field: 'orderBy',
      );
    }
  }
}
