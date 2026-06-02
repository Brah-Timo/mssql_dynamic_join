# Migration Guide — v1 → v2

This guide covers every breaking and additive change between
`mssql_dynamic_join` v1.0.0 and v2.0.0.

---

## Overview

v2.0.0 is a **major** release that introduces 12 new features.  Most of the
v1 public API is fully backwards-compatible.  The only required migration steps
are limited to:

1. Awareness of new **default behaviours** (bidirectional relations).
2. Handling of new **exceptions** that the engine may now throw.
3. Optional adoption of the new **fluent builder** syntax.

---

## Quick Compatibility Summary

| Change | Category | Action required |
|--------|----------|-----------------|
| `autoReverseRelations: true` is now the default | **Behavioural** | Verify tests; add `false` if forward-only is required |
| `JoinResolutionError` now less common (reverse edges help) | **Behavioural** | None |
| `AmbiguousJoinPathError` may now be thrown | **New exception** | Handle in your code or assign priorities |
| `JoinGraph.build()` signature changed | **API** | Add named parameter if calling directly |
| `JoinResolver` now takes optional `cache` | **API additive** | No action needed |
| `QueryExecutor` now takes optional `cache` | **API additive** | No action needed |
| `QueryResult` now has `debugInfo` field | **API additive** | No action needed |
| `EngineConfig` has two new optional fields | **API additive** | No action needed |

---

## Step-by-Step Migration

### 1. Bidirectional Relations (Breaking Default)

**v1 behaviour:** Relations were strictly directed (`A → B`).

**v2 behaviour:** `EngineConfig(autoReverseRelations: true)` is the new
default, which auto-generates reverse edges (`B → A`) for every declared
forward relation.

#### Impact

- Queries that previously threw `JoinResolutionError` (because the path was
  only reachable in reverse) will now succeed automatically.
- Tests that assert on graph edge counts must be updated.
- Tests that assert `JoinResolutionError` is thrown for a reverse path will
  now fail because the reverse path is auto-created.

#### Migration

**No code change needed** if you want the new bidirectional behaviour (recommended).

If you need the v1 forward-only behaviour (rare), add the flag explicitly:

```dart
// v1 equivalent — forward-only graph
final db = MSSQLJoinEngine.create(
  connectionString: '...',
  relations: { ... },
  autoReverseRelations: false,  // ← restore v1 behaviour
);
```

If you have unit tests that build `JoinGraph` directly:

```dart
// v1 test code
graph = JoinGraph()..build(relations);

// v2 test code — preserve forward-only for test clarity
graph = JoinGraph()..build(relations, autoReverseRelations: false);
```

---

### 2. New Exception: `AmbiguousJoinPathError`

v2 adds ambiguous-path detection.  When multiple equal-priority shortest
paths exist to a required table, the resolver now throws
`AmbiguousJoinPathError` instead of silently picking an arbitrary path.

#### When this triggers

A common topology that triggers ambiguity:

```dart
// orders → customers (direct)
// orders → invoices → customers (indirect, same length after reversal)
```

If both paths have the same length and neither has higher `priority`,
`AmbiguousJoinPathError` is thrown.

#### Migration

**Option A — Assign priority to the preferred path:**

```dart
'orders': {
  'customer': Relation(
    'customers', 'customer_id', 'id',
    priority: 10,  // ← wins when ambiguous
  ),
  'invoice': Relation('invoices', 'invoice_id', 'id'),
},
```

**Option B — Handle the exception:**

```dart
try {
  final rows = await db.query(select: [...], from: 'orders');
} on AmbiguousJoinPathError catch (e) {
  // e.rootTable, e.targetTable, e.competingPaths
  print('Ambiguous JOIN: ${e.competingPaths}');
  rethrow;
}
```

**Option C — Disable bidirectional resolution (avoids ambiguity from
reverse edges):**

```dart
EngineConfig(autoReverseRelations: false, ...)
```

---

### 3. `EngineConfig` — New Fields

Two new optional fields were added.  No migration needed; they default to
the v1-equivalent values.

```dart
EngineConfig(
  connectionString: '...',
  relations: {...},
  // --- new in v2 (all optional) ---
  joinPathCacheSize: 1000,      // was implicitly 0 in v1 (no cache)
  autoReverseRelations: true,   // was implicitly false in v1
  schema: null,                 // SchemaRegistry — optional
  retryPolicy: null,            // RetryPolicy — optional
  circuitBreaker: null,         // CircuitBreaker — optional
)
```

> **Note on `joinPathCacheSize`:** The LRU cache is enabled by default in v2
> with a 1 000-entry limit. This is a pure performance improvement with no
> observable behavioural change. To restore v1 behaviour (no cache), set
> `joinPathCacheSize: 0`.

---

### 4. `JoinGraph.build()` Signature Change

**v1 signature:**

```dart
void build(Map<String, Map<String, Relation>> relations)
```

**v2 signature:**

```dart
void build(
  Map<String, Map<String, Relation>> relations, {
  bool autoReverseRelations = true,
})
```

The new parameter is named and optional, so **existing call sites continue
to compile without change**.  The behaviour changes because the default is
now `true` instead of v1's implicit `false`.

If you construct `JoinGraph` directly (outside the engine), update test code
as described in Step 1.

---

### 5. `QueryResult` — New `debugInfo` Field

`QueryResult` now carries an optional `QueryDebugInfo? debugInfo` field.
Existing code that destructures or inspects `QueryResult` will continue to
compile because the field is nullable and was not present before.

To opt into debug information:

```dart
final result = await db.queryResult(
  select: ['orders.id'],
  from: 'orders',
  debugSql: true,          // ← enables debugInfo
);

final info = result.debugInfo!;
print('Cache hit: ${info.cacheHit}');
print('Execution: ${info.executionTime.inMilliseconds} ms');
print(info.report);        // full formatted report
```

---

### 6. Fluent Builder (Optional Adoption)

v2 adds `QueryBuilder` accessed via `db.from('table')`.  This is purely
additive — your existing `db.query(...)` calls continue to work unchanged.

**v1 style (still works in v2):**

```dart
final rows = await db.query(
  select: ['orders.id', 'customers.name'],
  from: 'orders',
  where: {'orders.status': 'paid'},
  limit: 20,
);
```

**v2 fluent style (optional):**

```dart
final rows = await db.from('orders')
    .select(['orders.id', 'customers.name'])
    .where({'orders.status': 'paid'})
    .limit(20)
    .fetch();
```

Both produce identical SQL.

---

### 7. Aggregate DSL (Optional Adoption)

Previously you would write raw SQL strings in the `select` list:

```dart
// v1 style
select: ['SUM(order_items.amount) AS revenue'],
```

v2 provides typed builders (the `sql` property produces the same string):

```dart
// v2 style — type-safe, no raw SQL
select: [sum('order_items.amount', as: 'revenue').sql],
```

Both forms continue to work.  The `sql` property generates the same bracket-
quoted T-SQL fragment.

---

### 8. New Feature APIs (All Additive)

The following APIs are new in v2 and require no migration.  Adopt them as
your needs evolve:

| Feature | API | Guide |
|---------|-----|-------|
| JOIN path cache statistics | `db.joinPathCache?.hits` | [debugging.md](debugging.md) |
| Pre-compiled queries | `CompiledQuery.compile(...)` | [api_reference.md](api_reference.md#compiledquery) |
| Schema validation | `SchemaRegistry(tables: {...})` | [schema_registry.md](schema_registry.md) |
| Transactions | `db.transaction((scope) async {...})` | [enterprise_features.md](enterprise_features.md) |
| Retry policy | `RetryPolicy(maxAttempts: 3, ...)` | [enterprise_features.md](enterprise_features.md) |
| Circuit breaker | `CircuitBreaker(failureThreshold: 5)` | [enterprise_features.md](enterprise_features.md) |
| Result caching | `QueryResultCache(maxSize: 500, ttl: ...)` | [enterprise_features.md](enterprise_features.md) |
| Identifier validation | `IdentifierValidator.validate(...)` | [security.md](security.md) |

---

## Full Diff: `pubspec.yaml`

No version constraint changes are required for Dart SDK or existing
dependencies.  The v2 package still requires Dart ≥ 3.0.

```yaml
# No changes needed — same constraints
environment:
  sdk: '>=3.0.0 <4.0.0'

dependencies:
  mssql_dynamic_join: ^2.0.0   # ← bump from ^1.0.0

dev_dependencies:
  test: ^1.24.0
  lints: ^3.0.0
```

---

## Checklist

- [ ] Review whether `autoReverseRelations: false` is needed for any existing test
- [ ] Add `on AmbiguousJoinPathError` handling (or assign `priority` to relations)
- [ ] Optionally set `joinPathCacheSize: 0` if you need v1 cache-free behaviour
- [ ] Optionally adopt the fluent `db.from(...).select(...).fetch()` API
- [ ] Optionally adopt `SchemaRegistry` for compile-time column validation
- [ ] Optionally add `RetryPolicy` / `CircuitBreaker` for production resilience

---

*See also: [API Reference](api_reference.md) · [Getting Started](getting_started.md) · [Enterprise Features](enterprise_features.md)*
