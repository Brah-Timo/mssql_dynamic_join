/// Formats and prints SQL debug output when `debugSql` is enabled.
///
/// This utility is intentionally a thin wrapper around `print` so that
/// it can be replaced in tests with a custom sink (dependency injection
/// via [SqlLogger.override]).
///
/// **Production usage**: Do not enable `debugSql: true` in release builds.
/// The logger output may contain sensitive filter values.
final class SqlLogger {
  // Private constructor: this class is a static-only utility namespace.
  const SqlLogger._();

  // ignore: avoid_print
  static void Function(String) _printer = print;

  /// Replaces the default `print` sink.
  ///
  /// Useful in unit tests to capture log lines without polluting `stdout`:
  /// ```dart
  /// final captured = <String>[];
  /// SqlLogger.override((line) => captured.add(line));
  /// ```
  // ignore: use_setters_to_change_properties
  static void override(void Function(String) printer) {
    _printer = printer;
  }

  /// Resets the logger to the default `print` sink.
  static void reset() {
    // ignore: avoid_print
    _printer = print;
  }

  /// Logs the generated SQL and its parameters.
  static void logQuery({
    required String sql,
    required Map<String, dynamic> params,
    Duration? elapsed,
  }) {
    final buf = StringBuffer()
      ..writeln()
      ..writeln('┌─────────────────────────────────────────────')
      ..writeln('│  [mssql_dynamic_join] Generated SQL')
      ..writeln('├─────────────────────────────────────────────');

    for (final line in sql.split('\n')) {
      buf.writeln('│  $line');
    }

    if (params.isNotEmpty) {
      buf.writeln('├─────────────────────────────────────────────');
      buf.writeln('│  Parameters:');
      for (final entry in params.entries) {
        buf.writeln('│    ${entry.key} = ${entry.value}');
      }
    }

    if (elapsed != null) {
      buf.writeln('├─────────────────────────────────────────────');
      buf.writeln('│  Execution time: ${elapsed.inMilliseconds} ms');
    }

    buf.write('└─────────────────────────────────────────────');

    _printer(buf.toString());
  }

  /// Logs any arbitrary string through the configured printer.
  static void log(String message) => _printer(message);

  /// Logs a warning without stopping execution.
  static void warn(String message) {
    _printer('[mssql_dynamic_join] WARNING: $message');
  }

  /// Logs a fatal error message (does not throw).
  static void error(String message) {
    _printer('[mssql_dynamic_join] ERROR: $message');
  }
}
