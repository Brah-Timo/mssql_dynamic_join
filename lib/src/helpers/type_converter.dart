/// Converts native Dart types to their MSSQL-compatible equivalents before
/// binding them as query parameters.
///
/// The MSSQL drivers used by Flutter (`mssql_connection`, `mssql_io`) accept
/// a limited set of Dart primitive types.  This converter normalizes the
/// full Dart type system to that subset:
///
/// | Dart type     | SQL type         | Dart → SQL output            |
/// |---------------|------------------|------------------------------|
/// | `String`      | NVARCHAR/VARCHAR | passed as-is                 |
/// | `int`         | INT/BIGINT       | passed as-is                 |
/// | `double`      | FLOAT/DECIMAL    | passed as-is                 |
/// | `bool`        | BIT              | `true` → `1`, `false` → `0` |
/// | `DateTime`    | DATETIME2        | ISO 8601 string              |
/// | `Duration`    | INT (seconds)    | `.inSeconds`                 |
/// | `null`        | NULL             | `null`                       |
/// | everything else | NVARCHAR       | `.toString()`                |
final class TypeConverter {
  // Prevent instantiation
  TypeConverter._();

  /// Converts [value] to a form the MSSQL driver can bind safely.
  ///
  /// Never throws; unknown types fall back to [Object.toString].
  static dynamic toSql(dynamic value) {
    if (value == null) return null;
    if (value is String) return value;
    if (value is int) return value;
    if (value is double) return value;
    if (value is num) return value;

    if (value is bool) {
      // MSSQL BIT column: 1 = true, 0 = false
      return value ? 1 : 0;
    }

    if (value is DateTime) {
      // ISO 8601 with millisecond precision: '2026-04-01T00:00:00.000'
      // MSSQL DATETIME2 accepts this format directly.
      return _formatDateTime(value);
    }

    if (value is Duration) {
      // Store durations as total seconds (INT column convention)
      return value.inSeconds;
    }

    // Fallback: convert to string — handles enums, custom classes, etc.
    return value.toString();
  }

  /// Formats a [DateTime] as an ISO 8601 string suitable for MSSQL DATETIME2.
  ///
  /// Output example: `'2026-04-01T00:00:00.000'`
  static String _formatDateTime(DateTime dt) {
    // Dart's toIso8601String() already produces the correct format.
    // We strip the trailing 'Z' if present (UTC marker) because MSSQL
    // stores dates in server-local time by convention in many projects.
    return dt.toIso8601String().replaceFirst('Z', '');
  }

  /// Converts a raw database value (as returned by the driver) back to a
  /// Dart-friendly type.
  ///
  /// Useful when post-processing query results.
  static dynamic fromSql(dynamic value) {
    if (value == null) return null;

    // Drivers sometimes return MSSQL BIT columns as int 0/1
    // We leave the decision to the caller; this method is a no-op pass-through
    // for now but provides an extension point.
    return value;
  }
}
