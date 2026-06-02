import '../exceptions/query_build_error.dart';
import 'conditions.dart';
import 'type_converter.dart';

/// Translates a `Map<String, dynamic>` condition map into a SQL `WHERE` or
/// `HAVING` clause fragment together with its bound parameters.
///
/// ### Supported value types
///
/// | Dart value                    | Generated SQL              |
/// |-------------------------------|----------------------------|
/// | `null`                        | `col IS NULL`              |
/// | [NotNullSentinel] (`notNull`) | `col IS NOT NULL`          |
/// | [BetweenCondition]            | `col BETWEEN @p AND @p`    |
/// | [LikeCondition]               | `col LIKE @p`              |
/// | [NotLikeCondition]            | `col NOT LIKE @p`          |
/// | [CompareCondition]            | `col > @p` (etc.)          |
/// | `List<dynamic>`               | `col IN (@p0, @p1, …)`     |
/// | Everything else               | `col = @p`                 |
///
/// ### SQL Injection protection
///
/// All values are emitted as named parameters (`@<prefix>_<n>`) — never
/// interpolated into the SQL string.  The returned [params] map is passed
/// verbatim to the database driver.
///
/// ### Usage
///
/// ```dart
/// final (clause, params) = ConditionBuilder.build(
///   conditions: {'orders.status': 'paid', 'orders.total': gt(100)},
///   paramPrefix: 'w',
/// );
/// // clause → "[orders].[status] = @w_0 AND [orders].[total] > @w_1"
/// // params → {'@w_0': 'paid', '@w_1': 100}
/// ```
final class ConditionBuilder {
  // Prevent instantiation
  ConditionBuilder._();

  /// Builds a SQL condition string and its bound parameter map.
  ///
  /// - [conditions]  — map of `columnRef → value`.
  /// - [paramPrefix] — short prefix for parameter names (`'w'`, `'h'`, …).
  ///
  /// Returns a record `({String clause, Map<String,dynamic> params})`.
  ///
  /// Throws [QueryBuildError] for unsupported value types.
  static (String clause, Map<String, dynamic> params) build({
    required Map<String, dynamic> conditions,
    String paramPrefix = 'p',
  }) {
    if (conditions.isEmpty) return ('1=1', {});

    final parts = <String>[];
    final params = <String, dynamic>{};
    var counter = 0;

    for (final entry in conditions.entries) {
      final col = _qualifyColumn(entry.key);
      final value = entry.value;
      final baseParam = '@${paramPrefix}_$counter';
      counter++;

      if (value == null) {
        // ── IS NULL ─────────────────────────────────────────────────
        parts.add('$col IS NULL');
      } else if (value is NotNullSentinel) {
        // ── IS NOT NULL ──────────────────────────────────────────────
        parts.add('$col IS NOT NULL');
      } else if (value is BetweenCondition) {
        // ── BETWEEN ──────────────────────────────────────────────────
        final startParam = '${baseParam}_start';
        final endParam = '${baseParam}_end';
        parts.add('$col BETWEEN $startParam AND $endParam');
        params[startParam] = TypeConverter.toSql(value.start);
        params[endParam] = TypeConverter.toSql(value.end);
      } else if (value is LikeCondition) {
        // ── LIKE ─────────────────────────────────────────────────────
        parts.add('$col LIKE $baseParam');
        params[baseParam] = value.pattern;
      } else if (value is NotLikeCondition) {
        // ── NOT LIKE ─────────────────────────────────────────────────
        parts.add('$col NOT LIKE $baseParam');
        params[baseParam] = value.pattern;
      } else if (value is CompareCondition) {
        // ── >, <, >=, <=, <> ─────────────────────────────────────────
        _validateOperator(value.operator);
        parts.add('$col ${value.operator} $baseParam');
        params[baseParam] = TypeConverter.toSql(value.value);
      } else if (value is List) {
        // ── IN ───────────────────────────────────────────────────────
        if (value.isEmpty) {
          // Empty IN list → always-false condition
          parts.add('1=0 /* empty IN list for $col */');
        } else {
          final inParams = <String>[];
          for (var i = 0; i < value.length; i++) {
            final p = '${baseParam}_in$i';
            inParams.add(p);
            params[p] = TypeConverter.toSql(value[i]);
          }
          parts.add('$col IN (${inParams.join(', ')})');
        }
      } else if (value is bool ||
          value is num ||
          value is String ||
          value is DateTime ||
          value is Duration) {
        // ── = (equality) ─────────────────────────────────────────────
        parts.add('$col = $baseParam');
        params[baseParam] = TypeConverter.toSql(value);
      } else {
        throw QueryBuildError(
          'Unsupported condition value type "${value.runtimeType}" for '
          'column "$col". '
          'Use null, a Dart primitive, List, BetweenCondition, '
          'LikeCondition, CompareCondition, or NotNullSentinel.',
          field: entry.key,
        );
      }
    }

    return (parts.join(' AND '), params);
  }

  // ─────────────────────────────────────────────────────────────────────
  // Private helpers
  // ─────────────────────────────────────────────────────────────────────

  /// Wraps a column reference in MSSQL bracket notation.
  ///
  /// `orders.total`  → `[orders].[total]`
  /// `total`         → `[total]`
  static String _qualifyColumn(String col) {
    final trimmed = col.trim();
    if (trimmed.contains('.')) {
      final idx = trimmed.indexOf('.');
      return '[${trimmed.substring(0, idx)}]'
          '.[${trimmed.substring(idx + 1)}]';
    }
    return '[$trimmed]';
  }

  /// Asserts that [op] is one of the allowed comparison operators to
  /// prevent operator-injection attacks.
  static void _validateOperator(String op) {
    const allowed = {'>', '<', '>=', '<=', '<>', '='};
    if (!allowed.contains(op)) {
      throw QueryBuildError(
        'Unsupported comparison operator "$op". '
        'Allowed operators: ${allowed.join(', ')}',
      );
    }
  }
}
