/// Abstract adapter between [MSSQLJoinEngine] and the underlying MSSQL
/// driver package.
///
/// ### Why an adapter?
///
/// The Flutter/Dart ecosystem has two competing packages for connecting to
/// Microsoft SQL Server:
///
/// - **`mssql_connection`** — Android, iOS, Windows (via native bridges)
/// - **`mssql_io`** — pure Dart, desktop, server-side
///
/// Both expose slightly different APIs.  [MssqlDriverAdapter] is a thin
/// interface that lets the engine call `connect`, `execute`, and
/// `disconnect` without knowing which driver is underneath.
///
/// ### Providing an adapter
///
/// Pass a concrete implementation when constructing [MSSQLJoinEngine]:
///
/// ```dart
/// // Using mssql_connection (Flutter mobile/Windows):
/// final db = MSSQLJoinEngine(
///   config: engineConfig,
///   adapter: MssqlConnectionAdapter(),   // ships with this package
/// );
///
/// // In tests — swap the real adapter for a mock:
/// final db = MSSQLJoinEngine(
///   config: engineConfig,
///   adapter: MockDriverAdapter(),
/// );
/// ```
///
/// A default [MssqlConnectionAdapter] that wraps `package:mssql_connection`
/// is provided in `connection/mssql_connection_adapter.dart`.
abstract interface class MssqlDriverAdapter {
  /// Opens a connection to the SQL Server described by [connectionString].
  ///
  /// Implementations must be idempotent: calling [connect] when already
  /// connected should be a no-op.
  ///
  /// Throws [ConnectionError] on failure.
  Future<void> connect(
    String connectionString, {
    Duration timeout = const Duration(seconds: 15),
  });

  /// Executes a SQL statement and returns the result rows.
  ///
  /// - [sql]    — the parameterized SQL string (with `@name` placeholders).
  /// - [params] — named parameter values to bind.
  ///
  /// Returns `List<Map<String, dynamic>>` where each map represents a row
  /// and uses the column name (or alias) as the key.
  ///
  /// Throws [ConnectionError] when the connection is lost.
  Future<List<Map<String, dynamic>>> execute(
    String sql,
    Map<String, dynamic> params,
  );

  /// Executes a non-query statement (INSERT / UPDATE / DELETE) and
  /// returns the number of affected rows.
  ///
  /// Default implementation delegates to [execute] and returns `0` — 
  /// override for accurate row counts.
  Future<int> executeNonQuery(
    String sql,
    Map<String, dynamic> params,
  ) async {
    await execute(sql, params);
    return 0;
  }

  /// Returns `true` when the adapter has an active database connection.
  bool get isConnected;

  /// Closes the connection and releases any held resources.
  Future<void> disconnect();
}

/// Extends [MssqlDriverAdapter] with transaction control.
///
/// Implement this interface in your concrete driver adapter if the underlying
/// SQL Server library supports explicit `BEGIN TRANSACTION` / `COMMIT` /
/// `ROLLBACK` calls.
///
/// The default [MssqlConnectionAdapter] does **not** implement this interface.
/// Override it in your app-level adapter when you need transactional writes.
///
/// ### Usage
///
/// ```dart
/// await engine.transaction((tx) async {
///   await tx.executeNonQuery(
///     'INSERT INTO orders (customer_id, total) VALUES (@cid, @total)',
///     {'@cid': 42, '@total': 150.00},
///   );
///   await tx.executeNonQuery(
///     'UPDATE customers SET balance = balance - @total WHERE id = @cid',
///     {'@cid': 42, '@total': 150.00},
///   );
/// });
/// ```
abstract interface class TransactionAdapter implements MssqlDriverAdapter {
  /// Begins a new database transaction.
  ///
  /// Throws when a transaction is already open on this adapter.
  Future<void> beginTransaction();

  /// Commits the current transaction.
  Future<void> commitTransaction();

  /// Rolls back the current transaction.
  Future<void> rollbackTransaction();

  /// Whether a transaction is currently open on this adapter.
  bool get inTransaction;
}
