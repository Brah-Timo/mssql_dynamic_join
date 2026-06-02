import '../exceptions/query_build_error.dart';

/// Validates and escapes SQL Server identifiers (table names, column names,
/// aliases, ORDER BY expressions) to prevent SQL injection through
/// identifier injection attacks.
///
/// ### Why identifier validation?
///
/// Parameterized queries protect *values* but not *identifiers* (table/column
/// names).  An attacker who can control a column name could inject SQL such as:
///
/// ```
/// orders].[id]; DROP TABLE orders--
/// ```
///
/// [IdentifierValidator] prevents this by:
/// 1. Checking identifiers against an allow-list of registered schema names.
/// 2. Rejecting any identifier that does not match the safe-character pattern.
/// 3. Escaping identifiers with SQL Server bracket notation `[name]`.
///
/// ### Safe pattern
///
/// An identifier is considered safe when it matches:
/// `[a-zA-Z_][a-zA-Z0-9_$#@]*`
///
/// This covers all legal SQL Server identifier characters.
///
/// ### Usage
///
/// ```dart
/// // Validate against registered tables/columns:
/// IdentifierValidator.validate('orders', knownTables);
///
/// // Escape for use in SQL:
/// final escaped = IdentifierValidator.escape('orders');  // → '[orders]'
///
/// // Validate + escape in one step:
/// final safe = IdentifierValidator.validateAndEscape('orders', knownTables);
/// ```
final class IdentifierValidator {
  // Prevent instantiation
  const IdentifierValidator._();

  /// Pattern that every safe identifier component must match.
  static final _safePattern = RegExp(r'^[a-zA-Z_][a-zA-Z0-9_$#@]*$');

  // ──────────────────────────────────────────────────────────────────────────
  // Core API
  // ──────────────────────────────────────────────────────────────────────────

  /// Validates that [identifier] is a safe SQL Server identifier.
  ///
  /// Throws [QueryBuildError] when:
  /// - [identifier] is empty.
  /// - [identifier] contains characters outside the safe pattern.
  /// - [allowedIdentifiers] is provided and [identifier] is not in it.
  ///
  /// Returns the identifier unchanged when valid.
  static String validate(
    String identifier, [
    Set<String>? allowedIdentifiers,
  ]) {
    if (identifier.isEmpty) {
      throw QueryBuildError(
        'Identifier must not be empty.',
        field: identifier,
      );
    }

    if (!_safePattern.hasMatch(identifier)) {
      throw QueryBuildError(
        'Identifier "$identifier" contains unsafe characters. '
        'Only letters, digits, underscores, \$, # and @ are permitted, '
        'and the identifier must start with a letter or underscore.',
        field: identifier,
      );
    }

    if (allowedIdentifiers != null && !allowedIdentifiers.contains(identifier)) {
      throw QueryBuildError(
        'Unknown identifier "$identifier". '
        'Register it in the SchemaRegistry or EngineConfig.relations.',
        field: identifier,
      );
    }

    return identifier;
  }

  /// Escapes an identifier using SQL Server bracket notation.
  ///
  /// - `orders`           → `[orders]`
  /// - `orders.order_id`  → `[orders].[order_id]`
  ///
  /// Does NOT validate — call [validate] first when consuming user input.
  static String escape(String identifier) {
    final trimmed = identifier.trim();
    if (trimmed.contains('.')) {
      final dot = trimmed.indexOf('.');
      final table = trimmed.substring(0, dot).trim();
      final col = trimmed.substring(dot + 1).trim();
      if (col == '*') return '[$table].*';
      return '[$table].[$col]';
    }
    if (trimmed == '*') return '*';
    return '[$trimmed]';
  }

  /// Validates [identifier] and then escapes it.
  ///
  /// Equivalent to `escape(validate(identifier, allowedIdentifiers))`.
  static String validateAndEscape(
    String identifier, [
    Set<String>? allowedIdentifiers,
  ]) =>
      escape(validate(identifier, allowedIdentifiers));

  /// Validates a `table.column` reference.
  ///
  /// Splits on the first `.` and validates both parts independently.
  ///
  /// Throws [QueryBuildError] when either part is invalid.
  static void validateColumnRef(
    String ref, {
    Set<String>? allowedTables,
    Set<String>? allowedColumns,
  }) {
    final trimmed = ref.trim();
    if (!trimmed.contains('.')) {
      // Bare column — validate just the column part
      validate(trimmed, allowedColumns);
      return;
    }

    final dot = trimmed.indexOf('.');
    final table = trimmed.substring(0, dot).trim();
    final col = trimmed.substring(dot + 1).trim();

    validate(table, allowedTables);
    if (col != '*') validate(col, allowedColumns);
  }

  /// Returns `true` when [identifier] passes the safe-character check.
  static bool isSafe(String identifier) =>
      identifier.isNotEmpty && _safePattern.hasMatch(identifier.trim());
}
