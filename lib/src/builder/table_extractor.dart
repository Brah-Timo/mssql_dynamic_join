/// Extracts the set of distinct table names referenced in a query's
/// column lists and condition maps.
///
/// The extractor scans all places where column references appear:
/// - [select] list
/// - [where] map keys
/// - [groupBy] list
/// - [having] map keys
///
/// Any reference of the form `tableName.columnName` contributes
/// `tableName` to the result set — provided it is not the root table
/// itself and not an aggregate function prefix.
///
/// This is an internal utility; it is not exposed in the public API.
final class TableExtractor {
  // Prevent instantiation
  const TableExtractor._();

  /// Extracts all referenced table names (excluding [rootTable] itself).
  ///
  /// Returns a `Set<String>` that can be passed directly to
  /// [JoinResolver.resolve] as `requiredTables`.
  static Set<String> extract({
    required String rootTable,
    required List<String> select,
    Map<String, dynamic>? where,
    List<String>? groupBy,
    Map<String, dynamic>? having,
  }) {
    final tables = <String>{};

    final allRefs = [
      ...select,
      ...(where?.keys ?? const <String>[]),
      ...(groupBy ?? const <String>[]),
      ...(having?.keys ?? const <String>[]),
    ];

    for (final ref in allRefs) {
      final table = _extractTable(ref);
      if (table != null &&
          table != rootTable &&
          !_isAggregatePrefix(table)) {
        tables.add(table);
      }
    }

    return tables;
  }

  /// Parses the table name from a `table.column` or `table.column ASC/DESC`
  /// reference.  Returns `null` for bare column names and aggregate
  /// expressions.
  static String? _extractTable(String ref) {
    // Strip direction keywords that appear in ORDER BY lists
    var cleaned = ref.trim();
    final upper = cleaned.toUpperCase();
    if (upper.endsWith(' DESC')) {
      cleaned = cleaned.substring(0, cleaned.length - 5).trim();
    } else if (upper.endsWith(' ASC')) {
      cleaned = cleaned.substring(0, cleaned.length - 4).trim();
    }

    // Aggregate or complex expression: skip
    if (cleaned.contains('(') || cleaned.contains(' AS ')) return null;

    final dotIdx = cleaned.indexOf('.');
    if (dotIdx <= 0) return null;

    return cleaned.substring(0, dotIdx).trim();
  }

  /// Returns `true` when [prefix] looks like the start of an aggregate
  /// function name (e.g. `SUM`, `COUNT`) rather than a table name.
  static bool _isAggregatePrefix(String prefix) {
    const aggregates = {'SUM', 'COUNT', 'AVG', 'MAX', 'MIN', 'STDEV', 'VAR'};
    return aggregates.contains(prefix.toUpperCase());
  }
}
