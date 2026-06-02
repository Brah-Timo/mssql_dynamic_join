import 'type_converter.dart';

/// Injects named parameters into a parameterized SQL string.
///
/// This is a **last-resort** fallback used when the underlying MSSQL driver
/// does not natively support named parameters (some older driver versions).
///
/// ### ⚠️ Security note
///
/// [ParamInjector] is NOT a primary SQL-injection defence — it is used only
/// when the driver's own parameter binding is unavailable.  The converter
/// applies minimal escaping (single-quote doubling for strings) but this
/// cannot cover every edge case.
///
/// Prefer using driver-level parameter binding wherever possible.  This
/// class is `@visibleForTesting` in practice; production code should go
/// through [MssqlConnector.execute] which tries native binding first.
final class ParamInjector {
  // Prevent instantiation
  ParamInjector._();

  /// Replaces every `@paramName` placeholder in [sql] with its
  /// SQL-literal representation from [params].
  ///
  /// Parameters are replaced longest-name-first to avoid partial matches
  /// (e.g. `@w_10` before `@w_1`).
  ///
  /// Returns the final SQL string with all placeholders substituted.
  static String inject(String sql, Map<String, dynamic> params) {
    if (params.isEmpty) return sql;

    var result = sql;

    // Sort by key length descending so longer keys are replaced first
    final sortedKeys = params.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    for (final key in sortedKeys) {
      final literal = _toLiteral(params[key]);
      result = result.replaceAll(key, literal);
    }

    return result;
  }

  /// Converts [value] to a SQL literal string.
  ///
  /// - `null`     → `NULL`
  /// - `String`   → `'escaped string'` (single-quotes doubled)
  /// - `num`/`int`/`double` → bare number
  /// - `bool`     → `1` or `0`
  /// - `DateTime` → `'ISO8601'`
  /// - everything else → `'toString()'`
  static String _toLiteral(dynamic value) {
    if (value == null) return 'NULL';

    final converted = TypeConverter.toSql(value);

    if (converted is String) {
      // Escape single quotes by doubling them
      final escaped = converted.replaceAll("'", "''");
      return "'$escaped'";
    }

    if (converted is num) return '$converted';

    // Fallback for any other type that TypeConverter returned
    final str = '$converted'.replaceAll("'", "''");
    return "'$str'";
  }
}
