# Getting Started with mssql_dynamic_join

`mssql_dynamic_join` is a production-grade, enterprise-ready dynamic SQL JOIN engine for Dart and Flutter applications connecting to Microsoft SQL Server.

Define your table relations **once** and the engine automatically:

- Discovers JOIN paths via **BFS graph traversal** (bidirectional by default)
- Generates fully **parameterized T-SQL** `SELECT` statements
- Executes queries through a **managed connection pool**
- Caches resolved JOIN paths with an **LRU cache**
- Detects **ambiguous paths** and resolves them with `priority`
- Validates identifiers against **SQL injection**
- Provides **rich debug output** including path, timing, and cache status

---

## Installation

Add to your `pubspec.yaml`:

```yaml
dependencies:
  mssql_dynamic_join: ^2.0.0
  mssql_connection: ^2.0.0   # Flutter mobile / Windows
  # OR:
  # mssql_io: ^1.0.0         # Pure Dart / Linux / server-side
```

---

## Minimal Setup

```dart
import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';

final db = MSSQLJoinEngine(
  config: EngineConfig(
    connectionString:
        'Server=192.168.1.100;Database=SalesDB;User=sa;Password=P@ssw0rd!',
    relations: {
      'orders': {
        'customer': Relation('customers', 'customer_id', 'id'),
        'items':    Relation('order_items', 'order_id', 'order_id'),
      },
      'order_items': {
        'product': Relation('products', 'product_id', 'id'),
      },
      'products': {
        'category': Relation('categories', 'category_id', 'id'),
      },
    },
  ),
);

// Open connections (once at app startup)
await db.initialize();

// Run a query — JOINs are resolved automatically
final rows = await db.query(
  select: [
    'customers.city',
    'products.name',
    sum('order_items.qty * order_items.price', as: 'revenue').sql,
  ],
  from: 'orders',
  where: {
    'orders.order_date': between(DateTime(2026, 4, 1), DateTime(2026, 4, 30)),
    'orders.status': 'paid',
  },
  groupBy: ['customers.city', 'products.name'],
  orderBy: ['revenue DESC'],
  limit: 20,
);

// Dispose on app close
await db.dispose();
```

---

## Fluent Query Builder

The fluent API provides better IntelliSense and immutable query composition:

```dart
final rows = await db.from('orders')
    .select(['orders.id', 'customers.name', 'orders.total'])
    .where({'orders.status': 'paid', 'orders.total': gt(100)})
    .orderBy(['orders.total DESC'])
    .limit(20)
    .fetch();
```

Partial builders are safe to store and reuse:

```dart
final base = db.from('orders').select(['orders.id', 'customers.name']);
final paid    = base.where({'orders.status': 'paid'});
final pending = base.where({'orders.status': 'pending'});
// Each query is independent; `base` is unchanged
```

---

## Factory Constructor

```dart
final db = MSSQLJoinEngine.create(
  connectionString: 'Server=…;Database=…;User=sa;Password=…',
  relations: {
    'orders': {
      'customer': Relation('customers', 'customer_id', 'id'),
    },
  },
  poolSize: 10,
  joinPathCacheSize: 2000,
  autoReverseRelations: true,   // default — enables both directions
);
await db.initialize();
```

---

## Connection Pool

The engine maintains a fixed pool of `poolSize` connections (default: 5).
Connections are opened at `initialize()` and kept alive for the engine lifetime.

```dart
print('Available: ${db.availableConnections}');
print('Busy:      ${db.busyConnections}');
```

---

## Bidirectional Resolution

With `autoReverseRelations: true` (the default), declaring `A → B` automatically
enables `B → A` resolution too:

```dart
// Declared: orders → customers
// Automatically works: customers → orders

final nodes = await db.query(
  select: ['orders.id', 'orders.total'],
  from: 'customers',  // start from customers!
  where: {'customers.id': 42},
);
```

---

## Preview SQL Without Executing

```dart
final sql = db.previewSql(
  select: ['customers.city', 'COUNT(*) AS cnt'],
  from: 'orders',
  groupBy: ['customers.city'],
);
print(sql); // inspect generated T-SQL before running
```

---

## Lifecycle in Flutter

```dart
class _MyAppState extends State<MyApp> {
  late final MSSQLJoinEngine db;

  @override
  void initState() {
    super.initState();
    db = MSSQLJoinEngine(config: myConfig);
    db.initialize(); // fire-and-forget; _ensureInitialized guards every query
  }

  @override
  void dispose() {
    db.dispose();
    super.dispose();
  }
}
```

---

## Next Steps

| Document | Topic |
|----------|-------|
| [Relations and Joins](relations_and_joins.md) | Graph model, bidirectional, ambiguous paths |
| [Condition Builders](condition_builders.md) | WHERE / HAVING condition factories |
| [Aggregate DSL](aggregate_dsl.md) | SUM, AVG, COUNT, MIN, MAX builders |
| [Schema Registry](schema_registry.md) | Identifier validation and safety |
| [Advanced Debugging](debugging.md) | JOIN path, cache info, execution time |
| [Connection Adapters](connection_adapters.md) | Custom driver integration |
| [Enterprise Features](enterprise_features.md) | Transactions, retry, circuit breaker |
| [API Reference](api_reference.md) | Complete method/class reference |
