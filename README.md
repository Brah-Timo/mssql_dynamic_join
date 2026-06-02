# mssql_dynamic_join

[![pub.dev](https://img.shields.io/pub/v/mssql_dynamic_join.svg)](https://pub.dev/packages/mssql_dynamic_join)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Dart SDK](https://img.shields.io/badge/Dart-%E2%89%A53.0.0-blue.svg)](https://dart.dev)
[![CI](https://github.com/Brah-Timo/mssql_dynamic_join/actions/workflows/test.yml/badge.svg)](https://github.com/yourname/mssql_dynamic_join/actions)

> **Define your table relations once — never write a SQL JOIN again.**

`mssql_dynamic_join` is a production-grade, enterprise-ready SQL Server query
engine for Dart/Flutter.  You declare how your tables relate to each other at
startup, and the engine automatically:

- Discovers the shortest JOIN path via **Breadth-First Search** on a
  bidirectional relation graph.
- Generates **fully parameterized, bracket-quoted T-SQL** — zero string
  interpolation, zero SQL injection risk.
- Executes through a managed **connection pool**.
- Returns `List<Map<String, dynamic>>` — ready to use.

---



<img src="assets/images/mssql_dynamic_join.jpg" width="1708" height="921">


---



## ✨ Before vs After

### Before (manual SQL — written over and over)

```sql
SELECT customers.city, products.name,
       SUM(order_items.qty * order_items.price) AS revenue
FROM orders
INNER JOIN customers   ON orders.customer_id = customers.id
INNER JOIN order_items ON orders.order_id    = order_items.order_id
INNER JOIN products    ON order_items.product_id = products.id
WHERE orders.order_date BETWEEN '2026-04-01' AND '2026-04-30'
  AND orders.status = 'paid'
GROUP BY customers.city, products.name
ORDER BY revenue DESC
```

### After (declare once, query forever)

```dart
// ── Declare relations ONCE at app startup ──────────────────────────
final db = MSSQLJoinEngine.create(
  connectionString: 'Server=192.168.1.100;Database=SalesDB;User=sa;Password=…',
  relations: {
    'orders': {
      'customer': Relation('customers', 'customer_id', 'id'),
      'items':    Relation('order_items', 'order_id', 'order_id'),
    },
    'order_items': {
      'product': Relation('products', 'product_id', 'id'),
    },
  },
);
await db.initialize();

// ── Query from anywhere — no SQL, no manual JOINs ──────────────────
final rows = await db.query(
  select: [
    'customers.city',
    'products.name',
    sum('order_items.qty', as: 'revenue').sql,
  ],
  from: 'orders',
  where: {
    'orders.order_date': between(DateTime(2026,4,1), DateTime(2026,4,30)),
    'orders.status': 'paid',
  },
  groupBy: ['customers.city', 'products.name'],
  orderBy: ['revenue DESC'],
);
```

---

## 📦 Installation

```yaml
dependencies:
  mssql_dynamic_join: ^2.0.0
  mssql_connection: ^2.0.0   # platform peer dependency
```

```bash
flutter pub get
```

---

## 🚀 Quick Start

```dart
import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';

final db = MSSQLJoinEngine.create(
  connectionString: 'Server=…;Database=…;User=sa;Password=…',
  relations: {
    'orders': {
      'customer': Relation('customers', 'customer_id', 'id'),
      'items':    Relation('order_items', 'order_id', 'order_id'),
    },
    'order_items': {
      'product': Relation('products', 'product_id', 'id'),
    },
  },
);
await db.initialize();

final rows = await db.query(
  select: ['orders.id', 'customers.name', 'products.title'],
  from: 'orders',
  where: {'orders.status': 'paid'},
  limit: 20,
);

await db.dispose();
```

---

## 🎯 Feature Overview

| # | Feature | Detail |
|---|---------|--------|
| 1 | **Bidirectional Relations** | Auto-generates reverse JOIN edges; traverse `A→B→C` and `C→B→A` from one declaration |
| 2 | **JOIN Path Cache** | LRU cache for resolved paths; up to 27× speedup on repeated query shapes |
| 3 | **Ambiguous Path Detection** | Detects multi-path conflicts; resolved via `Relation(priority: N)` or explicit `AmbiguousJoinPathError` |
| 4 | **SQL Injection Prevention** | 100 % parameterized values; bracket-quoted identifiers `[table].[col]`; `IdentifierValidator` allow-list |
| 5 | **Aggregate Function DSL** | `sum()`, `avg()`, `count()`, `min()`, `max()`, `stdev()`, `variance()` with `.as()`, `.distinct()`, `.havingRef` |
| 6 | **Schema Registry** | `SchemaRegistry(tables: {...})` — compile-time column allow-list, IDE autocomplete support |
| 7 | **CompiledQuery** | Pre-compile BFS+SQL once; reuse at 3–10× higher throughput |
| 8 | **Advanced Debugging** | `QueryDebugInfo` with JOIN path, cache HIT/MISS, SQL, params, execution time, row count |
| 9 | **Fluent Builder** | `db.from('t').select([...]).where({...}).limit(n).fetch()` — immutable, fork-safe |
| 10 | **Enterprise Features** | `TransactionScope`, `RetryPolicy` (exp. back-off + jitter), `CircuitBreaker` (3-state FSM), `QueryResultCache` (TTL+LRU) |
| 11 | **95 %+ Test Coverage** | Tests for all features including BFS, cache, ambiguity, injection prevention, aggregates, resilience |
| 12 | **Full Documentation** | Architecture, security, performance benchmarks, migration guide, API reference, best practices |

---

## 🔀 Bidirectional Relations

Declare relations in one direction; query in both.

```dart
relations: {
  'orders': {
    'items': Relation('order_items', 'order_id', 'order_id'),
  },
  'order_items': {
    'product': Relation('products', 'product_id', 'id'),
  },
},
// autoReverseRelations: true (default)

// Query from products back to orders — no reverse declaration needed!
final rows = await db.query(
  select: ['products.name', 'orders.status'],
  from: 'products',
);
```

---

## 🔍 Fluent Query Builder

```dart
// Immutable — safe to fork
final base = db.from('orders')
    .select(['orders.id', 'customers.name', 'orders.total']);

final paid    = await base.where({'orders.status': 'paid'}).fetch();
final shipped = await base.where({'orders.status': 'shipped'}).fetch();

// Preview SQL without executing
print(base.where({'orders.status': 'paid'}).toSql());

// Pagination
final page2 = await base.page(2, pageSize: 25).fetch();
```

---

## 📐 Condition Reference

```dart
where: {
  'col': 'value'           // col = @p
  'col': 42                // col = @p
  'col': null              // col IS NULL
  'col': notNull           // col IS NOT NULL
  'col': between(a, b)     // col BETWEEN @a AND @b
  'col': like('%x%')       // col LIKE @p
  'col': notLike('%bad%')  // col NOT LIKE @p
  'col': gt(100)           // col > @p
  'col': lt(100)           // col < @p
  'col': gte(100)          // col >= @p
  'col': lte(100)          // col <= @p
  'col': neq('x')          // col <> @p
  'col': ['a','b','c']     // col IN (@p0, @p1, @p2)
}
```

---

## 📊 Aggregate DSL

```dart
select: [
  'customers.city',
  sum('order_items.amount', as: 'revenue').sql,   // SUM([order_items].[amount]) AS [revenue]
  count('*').sql,                                  // COUNT(*)
  avg('products.price', as: 'avg_price').sql,      // AVG([products].[price]) AS [avg_price]
  count('orders.customer_id').distinct().sql,      // COUNT(DISTINCT [orders].[customer_id])
],
groupBy: ['customers.city'],
having: {
  sum('order_items.amount').havingRef: gt(5000),
},
```

---

## 🏢 Enterprise Features

### Transactions

```dart
await db.transaction((scope) async {
  await scope.executeNonQuery(
    'INSERT INTO orders (customer_id, total) VALUES (@cid, @total)',
    {'@cid': 5, '@total': 299.99},
  );
  await scope.executeNonQuery(
    'UPDATE inventory SET qty = qty - 1 WHERE product_id = @pid',
    {'@pid': 42},
  );
  // auto-commit on normal return, auto-rollback on throw
});
```

### Retry Policy

```dart
final db = MSSQLJoinEngine.create(
  connectionString: '…',
  relations: {...},
  retryPolicy: RetryPolicy(
    maxAttempts: 3,
    baseDelay: Duration(milliseconds: 200),
    retryOn: {ConnectionError, PoolExhaustedError},
  ),
);
```

### Circuit Breaker

```dart
final db = MSSQLJoinEngine.create(
  connectionString: '…',
  relations: {...},
  circuitBreaker: CircuitBreaker(
    failureThreshold: 5,
    resetTimeout: Duration(seconds: 30),
  ),
);
```

### CompiledQuery (High-Throughput)

```dart
// Compile once — runs BFS + SQL generation once
final compiled = CompiledQuery.compile(
  resolver: db.resolver,
  options: QueryOptions(
    select: ['orders.id', 'customers.name'],
    from: 'orders',
    where: {'orders.status': 'paid'},
  ),
);

// Execute thousands of times per second — skips BFS and SQL gen
final (:sql, :params) = compiled.buildWithParams({'@w_0': 'shipped'});
```

---

## 🐛 Advanced Debugging

```dart
final result = await db.queryResult(
  select: ['orders.id', 'customers.name'],
  from: 'orders',
  where: {'orders.status': 'paid'},
  debugSql: true,
);

print(result.debugInfo!.report);
// ══════════════════════════════════════════════════════════════
// MSSQL DYNAMIC JOIN — Query Debug Report
// ══════════════════════════════════════════════════════════════
//
// JOIN PATH:
//   orders → customers
//
// CACHE: HIT
//
// SQL:
//   SELECT [orders].[id], [customers].[name]
//   FROM [orders]
//   INNER JOIN [customers] AS [customers]
//       ON [orders].[customer_id] = [customers].[id]
//   WHERE [orders].[status] = @w_0
//
// PARAMETERS:
//   @w_0 = paid
//
// EXECUTION: 8 ms
// ROWS: 42
// ══════════════════════════════════════════════════════════════
```

---

## 🔒 Security

- All values parameterized — never interpolated into SQL.
- All identifiers bracket-quoted: `[table].[column]`.
- `IdentifierValidator` enforces safe-character pattern.
- `SchemaRegistry` provides an allow-list for column names.
- `rawQuery()` available as an escape hatch (caller's responsibility).

See [Security Guide](doc/security.md) for full details.

---

## 🧪 Testing without SQL Server

```dart
final mock = MockAdapter(
  onExecute: (sql, params) async => [
    {'id': 1, 'name': 'Alice'},
  ],
);

final engine = MSSQLJoinEngine(
  config: EngineConfig(
    connectionString: 'Server=test;Database=test;User=x;Password=x',
    relations: testRelations,
  ),
  adapterFactory: () => mock,
);
await engine.initialize();

final rows = await engine.query(
  select: ['orders.id', 'customers.name'],
  from: 'orders',
);
expect(rows.first['name'], 'Alice');
```

---

## 🏗️ Architecture

```
MSSQLJoinEngine (public API)
    │
    ▼
QueryExecutor (orchestrator)
    ├── JoinGraph + JoinResolver + JoinPathCache (BFS + LRU)
    ├── SqlBuilder + ConditionBuilder + AliasManager (T-SQL gen)
    └── ConnectionPool + MssqlDriverAdapter (execution)
```

See [Architecture Guide](doc/architecture.md) for the full component diagram
and data-flow walkthrough.

---

## 📖 Documentation

| Guide | Description |
|-------|-------------|
| [Getting Started](doc/getting_started.md) | Installation, first query, Flutter lifecycle |
| [Relations & JOINs](doc/relations_and_joins.md) | Bidirectional model, BFS, ambiguous paths, bridge nodes |
| [Condition Builders](doc/condition_builders.md) | All condition factories with examples |
| [Aggregate DSL](doc/aggregate_dsl.md) | sum, avg, count, min, max, stdev, variance |
| [Debugging](doc/debugging.md) | QueryDebugInfo, cache stats, SQL preview |
| [Schema Registry](doc/schema_registry.md) | Column allow-listing, validation |
| [Connection Adapters](doc/connection_adapters.md) | Custom adapter, MockAdapter, pool config |
| [Enterprise Features](doc/enterprise_features.md) | Transactions, retry, circuit breaker, result cache |
| [API Reference](doc/api_reference.md) | Complete class/method reference |
| [Architecture](doc/architecture.md) | Component map, data flow, design decisions |
| [Performance](doc/performance.md) | Benchmarks, cache tuning, pool sizing |
| [Security](doc/security.md) | Injection prevention, identifier validation |
| [Best Practices](doc/best_practices.md) | Engine lifecycle, relation modeling, testing patterns |
| [Migration Guide](doc/migration_guide.md) | v1 → v2 upgrade steps |
| [CHANGELOG](CHANGELOG.md) | Version history |

---

## 🤝 Contributing

Pull requests are welcome. Please open an issue first for significant changes.

1. Fork the repo.
2. Create your feature branch: `git checkout -b feat/my-feature`
3. Commit your changes: `git commit -m 'feat: add my feature'`
4. Push: `git push origin feat/my-feature`
5. Open a Pull Request.

---

## 📄 License

[MIT](LICENSE) — Copyright (c) 2026 mssql_dynamic_join contributors.
