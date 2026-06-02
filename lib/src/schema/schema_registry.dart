import '../exceptions/query_build_error.dart';

/// A metadata registry that records the known tables and columns in your
/// database schema.
///
/// ### Purpose
///
/// [SchemaRegistry] is an **optional** companion to [MSSQLJoinEngine].  It
/// enables:
///
/// 1. **Identifier validation** — reject any query that references an unknown
///    table or column, preventing typos and injection through identifiers.
/// 2. **IDE auto-completion support** — the registry exposes
///    [tablesForColumn] and [columnsForTable] for tooling integrations.
/// 3. **Query generation safety** — pass the registry to [IdentifierValidator]
///    to enforce column-name allow-listing.
///
/// ### Example
///
/// ```dart
/// final schema = SchemaRegistry(
///   tables: {
///     'orders': ['id', 'customer_id', 'status', 'order_date', 'total'],
///     'customers': ['id', 'name', 'email', 'city'],
///     'order_items': ['id', 'order_id', 'product_id', 'qty', 'price'],
///     'products': ['id', 'name', 'category_id', 'price'],
///   },
/// );
///
/// schema.validateTable('orders');             // OK
/// schema.validateColumn('orders', 'id');      // OK
/// schema.validateColumn('orders', 'unknown'); // throws QueryBuildError
/// ```
final class SchemaRegistry {
  /// Map of table name → list of column names.
  final Map<String, List<String>> _tables;

  /// Flattened set of all known table names.
  late final Set<String> _tableNames;

  /// Reverse map: column name → tables that contain this column.
  late final Map<String, Set<String>> _columnToTables;

  /// Creates a [SchemaRegistry] from the given [tables] map.
  ///
  /// - Keys   — table names (case-sensitive).
  /// - Values — list of column names belonging to each table.
  SchemaRegistry({required Map<String, List<String>> tables})
      : _tables = Map.unmodifiable(
          tables.map(
            (k, v) => MapEntry(k, List<String>.unmodifiable(v)),
          ),
        ) {
    _tableNames = Set.unmodifiable(_tables.keys.toSet());

    final reverseMap = <String, Set<String>>{};
    for (final entry in _tables.entries) {
      for (final col in entry.value) {
        reverseMap.putIfAbsent(col, () => {}).add(entry.key);
      }
    }
    _columnToTables = Map.unmodifiable(
      reverseMap.map((k, v) => MapEntry(k, Set.unmodifiable(v))),
    );
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Validation
  // ──────────────────────────────────────────────────────────────────────────

  /// Checks that [tableName] is registered.
  ///
  /// Throws [QueryBuildError] when unknown.
  void validateTable(String tableName) {
    if (!_tableNames.contains(tableName)) {
      throw QueryBuildError(
        'Unknown table "$tableName". '
        'Register it in the SchemaRegistry.',
        field: tableName,
      );
    }
  }

  /// Checks that [columnName] belongs to [tableName].
  ///
  /// Throws [QueryBuildError] when [tableName] is unknown or [columnName] is
  /// not listed for that table.
  void validateColumn(String tableName, String columnName) {
    validateTable(tableName);
    final cols = _tables[tableName]!;
    if (!cols.contains(columnName)) {
      throw QueryBuildError(
        'Unknown column "$columnName" on table "$tableName". '
        'Known columns: ${cols.join(', ')}.',
        field: '$tableName.$columnName',
      );
    }
  }

  /// Validates a `table.column` reference string.
  ///
  /// Accepts both `table.column` and bare `column` formats.
  void validateRef(String ref) {
    final trimmed = ref.trim();
    if (!trimmed.contains('.')) {
      // Bare column — can't validate table membership, just check it exists
      // in any registered table
      if (!_columnToTables.containsKey(trimmed)) {
        throw QueryBuildError(
          'Unknown column "$trimmed". '
          'It does not appear in any registered table.',
          field: trimmed,
        );
      }
      return;
    }

    final dot = trimmed.indexOf('.');
    final table = trimmed.substring(0, dot).trim();
    final col = trimmed.substring(dot + 1).trim();

    if (col == '*') {
      validateTable(table);
    } else {
      validateColumn(table, col);
    }
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Lookup
  // ──────────────────────────────────────────────────────────────────────────

  /// Returns all registered column names for [tableName].
  ///
  /// Returns an empty list when the table is not registered.
  List<String> columnsForTable(String tableName) =>
      _tables[tableName] ?? const [];

  /// Returns all table names that contain [columnName].
  Set<String> tablesForColumn(String columnName) =>
      _columnToTables[columnName] ?? const {};

  /// `true` when [tableName] is in the registry.
  bool hasTable(String tableName) => _tableNames.contains(tableName);

  /// `true` when [tableName] exists and has [columnName].
  bool hasColumn(String tableName, String columnName) =>
      hasTable(tableName) && (_tables[tableName]?.contains(columnName) ?? false);

  /// All registered table names.
  Set<String> get tableNames => _tableNames;

  /// All registered column names (across all tables).
  Set<String> get allColumns => Set.unmodifiable(_columnToTables.keys.toSet());

  /// Total number of registered tables.
  int get tableCount => _tables.length;

  /// Total number of unique column names across all tables.
  int get columnCount => _columnToTables.length;

  @override
  String toString() =>
      'SchemaRegistry(${_tables.length} tables, ${_columnToTables.length} unique columns)';
}
