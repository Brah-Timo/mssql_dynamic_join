import '../connection/transaction_adapter.dart';
import '../exceptions/connection_error.dart';

/// Provides a scoped transaction context passed to the callback in
/// [MSSQLJoinEngine.transaction].
///
/// ### Automatic commit / rollback
///
/// - The callback **returns normally** → [TransactionScope] commits.
/// - The callback **throws** → [TransactionScope] rolls back then rethrows.
///
/// ### Savepoints (manual control)
///
/// For nested transactions, call [savepoint] and [releaseSavepoint] /
/// [rollbackToSavepoint] directly.
///
/// ### Usage
///
/// ```dart
/// await engine.transaction((scope) async {
///   await scope.executeNonQuery(
///     'INSERT INTO orders (customer_id) VALUES (@cid)',
///     {'@cid': 5},
///   );
///   await scope.executeNonQuery(
///     'UPDATE inventory SET qty = qty - 1 WHERE product_id = @pid',
///     {'@pid': 99},
///   );
/// });
/// ```
final class TransactionScope {
  final TransactionAdapter _adapter;
  bool _committed = false;
  bool _rolledBack = false;
  int _savepointCounter = 0;

  /// Creates a [TransactionScope] bound to [adapter].
  TransactionScope(this._adapter);

  // ──────────────────────────────────────────────────────────────────────────
  // SQL execution within the transaction
  // ──────────────────────────────────────────────────────────────────────────

  /// Executes a SELECT statement within the transaction.
  Future<List<Map<String, dynamic>>> execute(
    String sql,
    Map<String, dynamic> params,
  ) =>
      _adapter.execute(sql, params);

  /// Executes a non-query (INSERT / UPDATE / DELETE) within the transaction.
  ///
  /// Returns the number of affected rows.
  Future<int> executeNonQuery(
    String sql,
    Map<String, dynamic> params,
  ) =>
      _adapter.executeNonQuery(sql, params);

  // ──────────────────────────────────────────────────────────────────────────
  // Savepoints
  // ──────────────────────────────────────────────────────────────────────────

  /// Creates a SQL Server savepoint named [name].
  Future<void> savepoint(String name) async {
    await _adapter.execute('SAVE TRANSACTION [$name]', {});
  }

  /// Releases (discards) the savepoint named [name].
  ///
  /// In SQL Server this is a no-op — savepoints are automatically cleaned up
  /// at commit/rollback.  Included for completeness.
  Future<void> releaseSavepoint(String name) async {
    // SQL Server does not have RELEASE SAVEPOINT — no-op
  }

  /// Rolls back to the savepoint named [name] without rolling back the
  /// entire transaction.
  Future<void> rollbackToSavepoint(String name) async {
    await _adapter.execute('ROLLBACK TRANSACTION [$name]', {});
  }

  /// Generates a unique savepoint name (auto-increment).
  String autoSavepointName() => 'sp_${++_savepointCounter}';

  // ──────────────────────────────────────────────────────────────────────────
  // State
  // ──────────────────────────────────────────────────────────────────────────

  /// Whether [commit] has been called.
  bool get isCommitted => _committed;

  /// Whether [rollback] has been called.
  bool get isRolledBack => _rolledBack;

  /// Whether the transaction is still active (not committed or rolled back).
  bool get isActive => !_committed && !_rolledBack;

  // ──────────────────────────────────────────────────────────────────────────
  // Internal lifecycle (called by MSSQLJoinEngine)
  // ──────────────────────────────────────────────────────────────────────────

  Future<void> _begin() => _adapter.beginTransaction();

  Future<void> _commit() async {
    if (!isActive) return;
    await _adapter.commitTransaction();
    _committed = true;
  }

  Future<void> _rollback() async {
    if (!isActive) return;
    try {
      await _adapter.rollbackTransaction();
    } catch (_) {
      // Best-effort rollback — ignore errors
    }
    _rolledBack = true;
  }

  /// Runs [callback] inside this transaction scope.
  ///
  /// Commits on success, rolls back on any exception.
  static Future<T> run<T>(
    TransactionAdapter adapter,
    Future<T> Function(TransactionScope scope) callback,
  ) async {
    final scope = TransactionScope(adapter);
    await scope._begin();
    try {
      final result = await callback(scope);
      await scope._commit();
      return result;
    } catch (e) {
      await scope._rollback();
      rethrow;
    }
  }
}

/// Thrown when a transaction operation is requested but the current adapter
/// does not implement [TransactionAdapter].
final class TransactionNotSupportedError extends ConnectionError {
  /// Creates a [TransactionNotSupportedError].
  TransactionNotSupportedError()
      : super(
          'This database adapter does not support transactions. '
          'Implement TransactionAdapter in your custom MssqlDriverAdapter.',
        );
}
