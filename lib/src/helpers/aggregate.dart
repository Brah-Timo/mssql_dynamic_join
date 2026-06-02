/// Fluent DSL for building T-SQL aggregate expressions.
///
/// Use the factory functions ([sum], [avg], [count], [min], [max]) to build
/// aggregate SELECT expressions without writing raw SQL strings.
///
/// ### Example
///
/// ```dart
/// final rows = await db.query(
///   select: [
///     'customers.city',
///     sum('order_items.amount', as: 'revenue').sql,
///     count('*').sql,
///     avg('products.price', as: 'avg_price').sql,
///   ],
///   from: 'orders',
///   groupBy: ['customers.city'],
///   having: {
///     sum('order_items.amount').havingRef: gt(1000),
///   },
/// );
/// ```
///
/// All methods return an [Aggregate] object whose [sql] property can be
/// placed directly in the `select` list.
final class Aggregate {
  final String _fn;
  final String _expr;
  final String? _alias;
  final bool _distinct;

  const Aggregate._(
    this._fn,
    this._expr, {
    String? alias,
    bool distinct = false,
  })  : _alias = alias,
        _distinct = distinct;

  // ──────────────────────────────────────────────────────────────────────────
  // Fluent modifiers
  // ──────────────────────────────────────────────────────────────────────────

  /// Returns a copy with the given SQL alias (the `AS` part).
  Aggregate as(String alias) =>
      Aggregate._(_fn, _expr, alias: alias, distinct: _distinct);

  /// Returns a copy that wraps the expression with `DISTINCT`.
  ///
  /// Example: `COUNT(DISTINCT orders.customer_id)`
  Aggregate distinct() =>
      Aggregate._(_fn, _expr, alias: _alias, distinct: true);

  // ──────────────────────────────────────────────────────────────────────────
  // SQL generation
  // ──────────────────────────────────────────────────────────────────────────

  /// The fully qualified aggregate expression for use in a `SELECT` list.
  ///
  /// Example outputs:
  /// - `SUM([order_items].[amount]) AS [revenue]`
  /// - `COUNT(*)`
  /// - `AVG(DISTINCT [products].[price]) AS [avg_price]`
  String get sql {
    final inner = _distinct ? 'DISTINCT ${_qualifyExpr(_expr)}' : _qualifyExpr(_expr);
    final base = '$_fn($inner)';
    if (_alias != null) return '$base AS [$_alias]';
    return base;
  }

  /// The bare function call without alias — useful as a `HAVING` clause key.
  ///
  /// Example: `SUM([order_items].[amount])`
  String get havingRef {
    final inner = _distinct ? 'DISTINCT ${_qualifyExpr(_expr)}' : _qualifyExpr(_expr);
    return '$_fn($inner)';
  }

  /// The alias name only (without brackets), or the [havingRef] when no
  /// alias was set.  Suitable as a result-map key.
  String get resultKey => _alias ?? havingRef;

  @override
  String toString() => sql;

  // ──────────────────────────────────────────────────────────────────────────
  // Private helpers
  // ──────────────────────────────────────────────────────────────────────────

  /// Bracket-qualifies a column reference or passes through `*` / raw exprs.
  static String _qualifyExpr(String expr) {
    final trimmed = expr.trim();
    if (trimmed == '*') return '*';
    if (trimmed.contains('(') || trimmed.contains(' ')) return trimmed;
    if (trimmed.contains('.')) {
      final dot = trimmed.indexOf('.');
      final table = trimmed.substring(0, dot).trim();
      final col = trimmed.substring(dot + 1).trim();
      if (col == '*') return '[$table].*';
      return '[$table].[$col]';
    }
    return '[$trimmed]';
  }
}

// ─── Factory functions ────────────────────────────────────────────────────────

/// Creates a `SUM(expr)` aggregate.
///
/// ```dart
/// sum('order_items.amount', as: 'revenue').sql
/// // → 'SUM([order_items].[amount]) AS [revenue]'
/// ```
Aggregate sum(String expr, {String? as}) =>
    Aggregate._('SUM', expr, alias: as);

/// Creates an `AVG(expr)` aggregate.
///
/// ```dart
/// avg('products.price', as: 'avg_price').sql
/// // → 'AVG([products].[price]) AS [avg_price]'
/// ```
Aggregate avg(String expr, {String? as}) =>
    Aggregate._('AVG', expr, alias: as);

/// Creates a `COUNT(expr)` aggregate.
///
/// Use `count('*')` for `COUNT(*)` and `count('table.col').distinct()` for
/// `COUNT(DISTINCT …)`.
///
/// ```dart
/// count('*').sql               // → 'COUNT(*)'
/// count('orders.id', as: 'total').sql  // → 'COUNT([orders].[id]) AS [total]'
/// ```
Aggregate count(String expr, {String? as}) =>
    Aggregate._('COUNT', expr, alias: as);

/// Creates a `MIN(expr)` aggregate.
Aggregate min(String expr, {String? as}) =>
    Aggregate._('MIN', expr, alias: as);

/// Creates a `MAX(expr)` aggregate.
Aggregate max(String expr, {String? as}) =>
    Aggregate._('MAX', expr, alias: as);

/// Creates a `STDEV(expr)` aggregate (sample standard deviation).
Aggregate stdev(String expr, {String? as}) =>
    Aggregate._('STDEV', expr, alias: as);

/// Creates a `VAR(expr)` aggregate (sample variance).
Aggregate variance(String expr, {String? as}) =>
    Aggregate._('VAR', expr, alias: as);
