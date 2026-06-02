# Enterprise Features

`mssql_dynamic_join` includes optional enterprise-grade features that can
be composed to build resilient, high-throughput, production-ready applications.

---

## Transactions

Execute multiple DML statements atomically.  The engine acquires one connection
from the pool, wraps the callback in `BEGIN TRANSACTION / COMMIT`, and
automatically rolls back on any exception.

### Requirements

Your adapter must implement `TransactionAdapter` (see [Connection Adapters](connection_adapters.md)).

### Usage

```dart
await db.transaction((scope) async {
  // All calls on `scope` share the same connection and transaction
  await scope.executeNonQuery(
    'INSERT INTO orders (customer_id, total) VALUES (@cid, @total)',
    {'@cid': customerId, '@total': amount},
  );
  await scope.executeNonQuery(
    'UPDATE customers SET balance = balance - @total WHERE id = @cid',
    {'@cid': customerId, '@total': amount},
  );
  // ← commits automatically when callback returns
  // ← rolls back automatically if any statement throws
});
```

### TransactionScope API

| Method | Description |
|--------|-------------|
| `execute(sql, params)` | SELECT within the transaction |
| `executeNonQuery(sql, params)` | INSERT/UPDATE/DELETE, returns row count |
| `savepoint(name)` | Create a SQL Server savepoint |
| `rollbackToSavepoint(name)` | Roll back to a named savepoint |
| `autoSavepointName()` | Generate unique savepoint names |
| `isCommitted` | Whether the transaction has committed |
| `isRolledBack` | Whether the transaction has rolled back |
| `isActive` | `!isCommitted && !isRolledBack` |

### Savepoints (Nested Operations)

```dart
await db.transaction((scope) async {
  // Outer operation
  await scope.executeNonQuery('INSERT INTO ...', {...});

  // Create a savepoint before risky operation
  final sp = scope.autoSavepointName();
  await scope.savepoint(sp);

  try {
    await scope.executeNonQuery('UPDATE ...', {...});
  } catch (_) {
    // Roll back only the risky part
    await scope.rollbackToSavepoint(sp);
  }
  // Outer INSERT still committed
});
```

---

## Retry Policy

Automatically retry failed operations with **exponential back-off + jitter**
to handle transient errors gracefully.

```dart
final policy = RetryPolicy(
  maxAttempts: 3,
  baseDelay: const Duration(milliseconds: 200),
  maxDelay: const Duration(seconds: 5),
  retryOn: {ConnectionError, PoolExhaustedError},  // empty = retry all
);

// Wrap any async operation
final rows = await policy.execute(() => db.query(
  select: ['orders.id'],
  from: 'orders',
));
```

### Delay Formula

```
delay = clamp(baseDelay * 2^attempt, baseDelay, maxDelay) + jitter
```

Where `jitter` is up to 20% of the computed delay to avoid thundering-herd.

### Configuration

| Parameter | Default | Description |
|-----------|---------|-------------|
| `maxAttempts` | `3` | Total attempts (including first) |
| `baseDelay` | `200ms` | Starting back-off delay |
| `maxDelay` | `5s` | Back-off ceiling |
| `retryOn` | `{}` (all) | Exception types that trigger retry |
| `rethrowOnExhaustion` | `true` | Rethrow last error after all attempts |

```dart
// Disable retries entirely
await RetryPolicy.noRetry.execute(() => db.rawQuery(...));
```

---

## Circuit Breaker

Prevents cascading failures when SQL Server is unavailable by short-circuiting
requests after a threshold of consecutive failures.

### State Machine

```
CLOSED ──(failures >= threshold)──► OPEN
  ▲                                    │
  │                      (resetTimeout elapses)
  │                                    ▼
  └──(probes succeed)──── HALF-OPEN ◄──┘
                               │
                      (probe fails)
                               ▼
                            OPEN
```

### Usage

```dart
final breaker = CircuitBreaker(
  failureThreshold: 5,       // open after 5 consecutive failures
  resetTimeout: const Duration(seconds: 30),  // probe after 30s
  halfOpenProbeCount: 2,     // close after 2 successful probes
);

try {
  final rows = await breaker.execute(
    () => db.query(select: ['orders.id'], from: 'orders'),
  );
} on CircuitOpenError catch (e) {
  // Fast-fail — no DB call made
  print('DB unavailable since ${e.openedAt}');
  print('Retry after ${e.resetTimeout.inSeconds}s');
  // Serve cached data or return a degraded response
}
```

### Configuration

| Parameter | Default | Description |
|-----------|---------|-------------|
| `failureThreshold` | `5` | Consecutive failures to open |
| `resetTimeout` | `30s` | Time to wait before probing |
| `halfOpenProbeCount` | `2` | Probes needed to re-close |

### Status

```dart
breaker.state              // CircuitState.closed / open / halfOpen
breaker.isClosed           // true when normal operation
breaker.isOpen             // true when fail-fast
breaker.consecutiveFailures
breaker.reset()            // manually close the circuit
```

---

## Query Result Cache

Cache entire query result sets for reference data that rarely changes:

```dart
final resultCache = QueryResultCache(
  maxSize: 500,
  ttl: const Duration(minutes: 5),
);

// Check cache first
final key = QueryResultCache.buildKey(sql, params);
final cached = resultCache.get(key);

if (cached != null) {
  return cached;  // cache hit
}

// Execute and store
final rows = await db.query(select: [...], from: '...');
resultCache.put(key, rows);
return rows;
```

### When to use

✅ Reference / lookup data (countries, categories, currencies)  
✅ Expensive aggregation reports served slightly stale  
❌ Real-time transactional data (orders, inventory, balances)

### Configuration

| Parameter | Default | Description |
|-----------|---------|-------------|
| `maxSize` | `500` | Max cached results; `0` = disabled |
| `ttl` | `5 min` | Entry lifetime |

### Statistics

```dart
resultCache.hits
resultCache.misses
resultCache.evictions   // LRU + TTL evictions
resultCache.hitRatio
resultCache.size
resultCache.resetStats()
```

---

## JOIN Path Cache

Separate from the result cache, the JOIN path cache stores the *structural*
BFS resolution so identical query shapes skip the graph walk entirely.

```dart
// Configure size at engine creation
EngineConfig(
  joinPathCacheSize: 2000,  // default: 1000; 0 = disabled
)

// Inspect
final cache = db.joinPathCache;
print('${cache.hits} hits / ${cache.misses} misses');

// Invalidate after schema changes
cache.invalidate('orders');   // remove entries mentioning 'orders'
cache.clear();                // remove everything
```

---

## Pre-Compiled Queries

For extremely high-throughput workloads where the same query *shape* runs
thousands of times per second, compile it once and skip the BFS:

```dart
// Compile once at startup (synchronous)
final compiled = CompiledQuery.compile(
  resolver: engine.resolver,
  options: QueryOptions(
    select: ['orders.id', 'customers.name'],
    from: 'orders',
    where: {'orders.status': 'paid'},
  ),
);

// Execute many times — only parameter binding changes
final (:sql, :params) = compiled.buildWithParams({'@w_0': 'shipped'});
final rows = await db.rawQuery(sql, params);
```

### Performance Comparison

| Stage | Without CompiledQuery | With CompiledQuery |
|-------|-----------------------|---------------------|
| Table extraction | ✅ runs each call | ⛔ skipped |
| BFS traversal | ✅ runs each call | ⛔ skipped |
| SQL generation | ✅ runs each call | ⛔ skipped |
| Parameter binding | ✅ runs | ✅ runs |
| DB execution | ✅ runs | ✅ runs |

---

## Read-Only Connections

Indicate to downstream tooling that a connection is read-only:

```dart
// Create a separate engine for read workloads
final readEngine = MSSQLJoinEngine.create(
  connectionString: 'Server=read-replica;Database=SalesDB;User=ro_user;Password=…',
  relations: {...},
  poolSize: 10,
);

// Write workloads
final writeEngine = MSSQLJoinEngine.create(
  connectionString: 'Server=primary;…',
  relations: {...},
  poolSize: 5,
);
```

---

## Combining Patterns

```dart
// Retry + circuit breaker + compiled query
final policy = RetryPolicy(maxAttempts: 3, baseDelay: Duration.zero);
final breaker = CircuitBreaker(failureThreshold: 5);

Future<List<Map<String, dynamic>>> queryWithResilience(
  MSSQLJoinEngine db,
  QueryOptions options,
) async {
  return breaker.execute(
    () => policy.execute(
      () => db.query(
        select: options.select,
        from: options.from,
        where: options.where,
      ),
    ),
  );
}
```
