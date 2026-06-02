/// Manages unique SQL aliases for every table that appears in a query.
///
/// When the same physical table appears more than once in a query (e.g. a
/// self-join on `employees` to retrieve manager rows), a plain `tableName`
/// alias would create an ambiguous reference.  [AliasManager] guarantees
/// uniqueness by appending a numeric suffix:
///
/// ```
/// employees          →  employees        (first occurrence)
/// employees (again)  →  employees_2      (second occurrence)
/// employees (again)  →  employees_3      (third occurrence)
/// ```
///
/// ### Lifecycle
///
/// A new [AliasManager] is created per query inside [MSSQLJoinEngine.query],
/// so alias counters are never shared between concurrent requests.
final class AliasManager {
  /// Counter per base table name: tracks how many times a table has been
  /// registered so far.
  final _counters = <String, int>{};

  /// Ordered list of aliases assigned to each base table name.
  /// The *first* element is the canonical alias (no suffix).
  final _tableAliases = <String, List<String>>{};

  // Reverse map: alias → original table name (useful for debugging)
  final _aliasToTable = <String, String>{};

  /// Registers [tableName] and returns a **new** unique SQL alias.
  ///
  /// - First call for a given [tableName] returns the name itself.
  /// - Each subsequent call returns `${tableName}_${n}` where *n* starts at 2.
  ///
  /// Every call always allocates a fresh alias, allowing the same physical
  /// table to appear multiple times in one query (self-joins).
  String register(String tableName) {
    final count = (_counters[tableName] ?? 0) + 1;
    _counters[tableName] = count;

    final alias = count == 1 ? tableName : '${tableName}_$count';
    _tableAliases.putIfAbsent(tableName, () => []).add(alias);
    _aliasToTable[alias] = tableName;
    return alias;
  }

  /// Returns the **first** (canonical) alias previously assigned to
  /// [tableName], or `null` if [tableName] has not been registered yet.
  String? getAlias(String tableName) {
    final list = _tableAliases[tableName];
    return list == null || list.isEmpty ? null : list.first;
  }

  /// Returns the original table name for a given [alias], or `null`.
  String? getTable(String alias) => _aliasToTable[alias];

  /// All registered `tableName → first alias` pairs (unmodifiable).
  Map<String, String> get allAliases {
    final result = <String, String>{};
    for (final entry in _tableAliases.entries) {
      if (entry.value.isNotEmpty) {
        result[entry.key] = entry.value.first;
      }
    }
    return Map.unmodifiable(result);
  }

  /// Resets all state.  Useful in unit tests.
  void reset() {
    _counters.clear();
    _tableAliases.clear();
    _aliasToTable.clear();
  }
}
