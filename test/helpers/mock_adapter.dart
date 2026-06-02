import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';

/// An in-memory [MssqlDriverAdapter] that returns pre-programmed responses.
///
/// Used in all unit and integration tests so no real SQL Server connection
/// is required.
///
/// ### Usage
///
/// ```dart
/// final mock = MockAdapter(
///   onExecute: (_sql, _params) async => [
///     {'id': 1, 'name': 'Alice'},
///   ],
/// );
/// ```
final class MockAdapter implements MssqlDriverAdapter {
  bool _connected = false;

  /// Callback invoked when [execute] is called.
  ///
  /// Return your fake rows here.
  final Future<List<Map<String, dynamic>>> Function(
    String sql,
    Map<String, dynamic> params,
  )? onExecute;

  /// All SQL strings passed to [execute], in call order.
  final List<String> capturedSql = [];

  /// All parameter maps passed to [execute], in call order.
  final List<Map<String, dynamic>> capturedParams = [];

  /// Creates a [MockAdapter].
  MockAdapter({this.onExecute});

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(
    String connectionString, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    _connected = true;
  }

  @override
  Future<List<Map<String, dynamic>>> execute(
    String sql,
    Map<String, dynamic> params,
  ) async {
    capturedSql.add(sql);
    capturedParams.add(Map.unmodifiable(params));

    if (onExecute != null) {
      return onExecute!(sql, params);
    }

    return const [];
  }

  @override
  Future<int> executeNonQuery(
    String sql,
    Map<String, dynamic> params,
  ) async {
    await execute(sql, params);
    return 0;
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
  }

  /// Clears all captured SQL and parameter records.
  void reset() {
    capturedSql.clear();
    capturedParams.clear();
  }
}
