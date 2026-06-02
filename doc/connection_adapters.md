# Connection Adapters

`mssql_dynamic_join` is **driver-agnostic**.  The engine talks to the database
through a thin `MssqlDriverAdapter` interface.  You choose (or write) the
concrete implementation that matches your target platform and MSSQL library.

---

## Why an Adapter?

The Dart/Flutter ecosystem has multiple MSSQL packages:

| Package | Platforms |
|---------|-----------|
| `mssql_connection` | Android, iOS, Windows (native bridges) |
| `mssql_io` | Pure Dart, Linux, server-side |

By abstracting the driver behind an interface, `mssql_dynamic_join` compiles
and runs with **either** package — or with a custom driver — without any engine
code changes.

---

## MssqlDriverAdapter Interface

```dart
abstract interface class MssqlDriverAdapter {
  Future<void> connect(
    String connectionString, {
    Duration timeout = const Duration(seconds: 15),
  });

  Future<List<Map<String, dynamic>>> execute(
    String sql,
    Map<String, dynamic> params,
  );

  /// Default implementation delegates to execute() and returns 0.
  /// Override for accurate affected-row counts.
  Future<int> executeNonQuery(
    String sql,
    Map<String, dynamic> params,
  );

  bool get isConnected;
  Future<void> disconnect();
}
```

---

## Built-in Reference Adapter

`MssqlConnectionAdapter` ships with the package as a **documentation template**
for how a real adapter would integrate `package:mssql_connection`.

> ⚠️ It is a stub that throws `ConnectionError` to guide you to implement the
> real driver calls in your app.

---

## Writing a Custom Adapter

### 1. Add the MSSQL package to your app's `pubspec.yaml`

```yaml
dependencies:
  mssql_connection: ^2.0.0
  mssql_dynamic_join: ^2.0.0
```

### 2. Implement `MssqlDriverAdapter`

```dart
import 'package:mssql_connection/mssql_connection.dart';
import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';

final class MyMssqlAdapter implements MssqlDriverAdapter {
  final _conn = MssqlConnection.getInstance();
  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(
    String connectionString, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (_connected) return;
    final parts = _parse(connectionString);
    _connected = await _conn.connect(
      ip:             parts['Server']!,
      port:           parts['Port'] ?? '1433',
      databaseName:   parts['Database']!,
      username:       parts['User']!,
      password:       parts['Password']!,
      timeoutInSeconds: timeout.inSeconds,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> execute(
    String sql,
    Map<String, dynamic> params,
  ) async {
    final injected = ParamInjector.inject(sql, params);
    final result = await _conn.getData(injected);
    return List<Map<String, dynamic>>.from(result);
  }

  @override
  Future<int> executeNonQuery(
    String sql,
    Map<String, dynamic> params,
  ) async {
    final injected = ParamInjector.inject(sql, params);
    return await _conn.writeData(injected);
  }

  @override
  Future<void> disconnect() async {
    await _conn.disconnect();
    _connected = false;
  }

  Map<String, String> _parse(String cs) {
    final map = <String, String>{};
    for (final part in cs.split(';')) {
      final idx = part.indexOf('=');
      if (idx > 0) map[part.substring(0, idx).trim()] = part.substring(idx + 1).trim();
    }
    return map;
  }
}
```

### 3. Pass to the engine

```dart
final db = MSSQLJoinEngine(
  config: EngineConfig(
    connectionString: 'Server=192.168.1.100;Database=SalesDB;User=sa;Password=P@ssw0rd!',
    relations: {...},
  ),
  adapterFactory: MyMssqlAdapter.new,  // ← factory creates one per pool slot
);
```

---

## Transaction Adapter

To support `MSSQLJoinEngine.transaction()`, implement `TransactionAdapter`:

```dart
abstract interface class TransactionAdapter extends MssqlDriverAdapter {
  Future<void> beginTransaction();
  Future<void> commitTransaction();
  Future<void> rollbackTransaction();
  bool get inTransaction;
}
```

```dart
final class MyTransactionAdapter
    extends MyMssqlAdapter
    implements TransactionAdapter {

  bool _inTx = false;

  @override
  bool get inTransaction => _inTx;

  @override
  Future<void> beginTransaction() async {
    await _conn.writeData('BEGIN TRANSACTION');
    _inTx = true;
  }

  @override
  Future<void> commitTransaction() async {
    await _conn.writeData('COMMIT');
    _inTx = false;
  }

  @override
  Future<void> rollbackTransaction() async {
    await _conn.writeData('ROLLBACK');
    _inTx = false;
  }
}
```

---

## MockAdapter (for Testing)

The test helper `MockAdapter` lets you test engine logic without a real database:

```dart
import 'test/helpers/mock_adapter.dart';

final mock = MockAdapter(
  onExecute: (sql, params) async => [
    {'id': 1, 'name': 'Alice'},
    {'id': 2, 'name': 'Bob'},
  ],
);

final engine = MSSQLJoinEngine(
  config: myConfig,
  adapterFactory: () => mock,
);
await engine.initialize();

final rows = await engine.query(
  select: ['orders.id', 'customers.name'],
  from: 'orders',
);

// Inspect captured SQL
print(mock.capturedSql.first);
print(mock.capturedParams.first);
```

---

## Connection Pool Configuration

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `poolSize` | `int` | `5` | Max concurrent connections |
| `connectionTimeout` | `Duration` | `15s` | Per-connection open timeout |
| `acquireTimeout` | `Duration` | `30s` | Max wait time for a free slot |

```dart
EngineConfig(
  poolSize: 20,
  connectionTimeout: const Duration(seconds: 30),
  ...
)
```

Pool status:

```dart
db.availableConnections  // free slots
db.busyConnections       // in-use slots
```

---

## Connection String Format

```
Server=<host>;Port=<port>;Database=<db>;User=<login>;Password=<password>
```

All keys are case-insensitive.  The `Port` key is optional (defaults to 1433).

```dart
ConnectionStringParser.parse(
  'Server=192.168.1.100;Database=SalesDB;User=sa;Password=P@ssw0rd!'
);
// → {server: '192.168.1.100', database: 'SalesDB', user: 'sa', password: 'P@ssw0rd!'}
```
