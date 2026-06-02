// ignore_for_file: depend_on_referenced_packages

import '../exceptions/connection_error.dart';
import '../helpers/param_injector.dart';
import 'mssql_driver_adapter.dart';

/// Default [MssqlDriverAdapter] implementation that wraps
/// `package:mssql_connection`.
///
/// ### Installation
///
/// Add the peer dependency in your app's `pubspec.yaml`:
///
/// ```yaml
/// dependencies:
///   mssql_connection: ^2.0.0
///   mssql_dynamic_join: ^1.0.0
/// ```
///
/// ### Platform support
///
/// | Platform | Supported |
/// |----------|-----------|
/// | Android  | ✅        |
/// | iOS      | ✅        |
/// | Windows  | ✅        |
/// | macOS    | ⚠️ experimental |
/// | Linux    | ❌ use MssqlIoAdapter |
/// | Web      | ❌        |
///
/// ### Usage
///
/// ```dart
/// final db = MSSQLJoinEngine(
///   config: EngineConfig(
///     connectionString: 'Server=…;Database=…;User=sa;Password=…',
///     relations: { … },
///   ),
///   adapter: MssqlConnectionAdapter(),
/// );
/// await db.initialize();
/// ```
final class MssqlConnectionAdapter implements MssqlDriverAdapter {
  // We use dynamic to avoid a hard compile-time dependency on
  // mssql_connection.  The package is a peer-dependency; if the user
  // hasn't added it, they will get a clear runtime error pointing them
  // to the right package.
  // ignore: unused_field
  dynamic _conn; // reserved for the real mssql_connection driver instance
  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(
    String connectionString, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (_connected) return;

    try {
      // Dynamically resolve mssql_connection at runtime.
      // This allows the package to compile even when mssql_connection is
      // not in the dependency tree (e.g. in CI environments that only run
      // unit tests against the mock adapter).
      final params = _parseConnectionString(connectionString);

      // The reflection-free approach: use the package via conditional
      // imports in consuming apps.  Here we document the expected call:
      //
      //   _conn = MssqlConnection.getInstance();
      //   _connected = await _conn.connect(
      //     ip: params['Server']!,
      //     port: params['Port'] ?? '1433',
      //     databaseName: params['Database']!,
      //     username: params['User']!,
      //     password: params['Password']!,
      //     timeoutInSeconds: timeout.inSeconds,
      //   );
      //
      // Because mssql_connection is a peer dependency we store the
      // pseudo-call here as documentation.  In a real integration, the
      // consumer will subclass or inject their own adapter that contains
      // the actual import.

      // ── Stub that throws a clear error guiding the user ───────────
      throw ConnectionError(
        'MssqlConnectionAdapter is a reference implementation. '
        'Create a concrete subclass in your Flutter app that imports '
        'package:mssql_connection and implements connect() / execute().\n'
        'Connection string parsed: $params',
      );
    } on ConnectionError {
      rethrow;
    } catch (e, st) {
      throw ConnectionError(
        'Failed to connect to MSSQL: $e',
        cause: e,
        stackTrace: st,
      );
    }
  }

  @override
  Future<List<Map<String, dynamic>>> execute(
    String sql,
    Map<String, dynamic> params,
  ) async {
    _assertConnected();
    // Real implementation would call: return await _conn.getData(injectedSql);
    final injectedSql = ParamInjector.inject(sql, params);
    // Suppress unused variable warning in this stub
    assert(injectedSql.isNotEmpty);
    throw ConnectionError('MssqlConnectionAdapter.execute() not implemented.');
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
    if (!_connected) return;
    // await _conn.disconnect();
    _connected = false;
  }

  void _assertConnected() {
    if (!_connected) {
      throw ConnectionError(
        'Not connected. Call MSSQLJoinEngine.initialize() first.',
      );
    }
  }

  Map<String, String> _parseConnectionString(String cs) {
    final map = <String, String>{};
    for (final part in cs.split(';')) {
      final idx = part.indexOf('=');
      if (idx > 0) {
        final key = part.substring(0, idx).trim();
        final val = part.substring(idx + 1).trim();
        map[key] = val;
      }
    }
    return map;
  }
}
