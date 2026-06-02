# Advanced Debugging

`mssql_dynamic_join` provides rich debugging output that goes far beyond
simply printing the generated SQL.  Each query can expose:

- The complete generated T-SQL statement
- All bound parameter values
- The resolved JOIN path (which tables were joined and in what order)
- Whether the JOIN path was served from the LRU cache (hit or miss)
- Total round-trip execution time in milliseconds
- Row count

---

## Enabling Debug Mode

### Per-query

```dart
final result = await db.queryResult(
  select: ['customers.city', 'COUNT(*) AS cnt'],
  from: 'orders',
  groupBy: ['customers.city'],
  debugSql: true,   // ← enable for this query only
);

// Access the structured debug info
final info = result.debugInfo;
if (info != null) {
  print(info.report);  // formatted multi-section report
}
```

### Engine-wide

```dart
EngineConfig(
  connectionString: '...',
  relations: {...},
  debugSql: true,   // ← all queries log by default
)
```

---

## Debug Report Format

```
══════════════════════════════════════════════════════════════
MSSQL DYNAMIC JOIN — Query Debug Report
══════════════════════════════════════════════════════════════

JOIN PATH:
  orders → order_items → products → categories

CACHE: MISS

SQL:
  SELECT [customers].[city], COUNT(*) AS cnt
  FROM [orders]
  INNER JOIN [customers] AS [customers]
      ON [orders].[customer_id] = [customers].[id]
  GROUP BY [customers].[city]

PARAMETERS:
  (none)

EXECUTION: 14 ms
ROWS: 8
══════════════════════════════════════════════════════════════
```

---

## QueryDebugInfo Properties

| Property | Type | Description |
|----------|------|-------------|
| `sql` | `String` | The exact SQL that was executed |
| `params` | `Map<String, dynamic>` | All bound parameters |
| `joinNodes` | `List<JoinNode>` | Ordered list of JOINed tables |
| `executionTime` | `Duration` | Total round-trip duration |
| `cacheHit` | `bool` | Whether JOIN path came from cache |
| `rootTable` | `String` | The FROM table |
| `rowCount` | `int` | Number of rows returned |
| `report` | `String` | Formatted human-readable report |

---

## Accessing Debug Info

```dart
final result = await db.queryResult(
  select: ['orders.id', 'customers.name'],
  from: 'orders',
  debugSql: true,
);

final info = result.debugInfo!;

// JOIN path as a string
final path = [result.executedSql];  // or use info.joinNodes
print('Tables joined: ${info.joinNodes.map((n) => n.tableName).join(' → ')}');

// Timing
print('Query took: ${info.executionTime.inMilliseconds} ms');

// Cache
print('Cache: ${info.cacheHit ? 'HIT' : 'MISS'}');

// Parameters
for (final e in info.params.entries) {
  print('  ${e.key} = ${e.value}');
}
```

---

## Cache Statistics

```dart
final cache = db.joinPathCache;

print('Cache size:  ${cache.size}');
print('Cache hits:  ${cache.hits}');
print('Cache misses: ${cache.misses}');
print('Hit ratio:   ${(cache.hitRatio * 100).toStringAsFixed(1)}%');

// Reset counters (does not clear data)
cache.resetStats();
```

---

## Custom SQL Logger

Override the default `print`-based logger for integration with your logging
framework:

```dart
SqlLogger.sink = (message) => myLogger.debug(message);
```

This affects all `debugSql: true` query output.

---

## PreviewSql

Generate and inspect the SQL **without** hitting the database:

```dart
// Works even before initialize()
final sql = db.previewSql(
  select: ['orders.id', 'customers.name', 'products.name'],
  from: 'orders',
  where: {'orders.status': 'paid'},
  orderBy: ['orders.id DESC'],
  limit: 10,
);
print(sql);
```

---

## CompiledQuery Diagnostics

```dart
final compiled = CompiledQuery.compile(
  resolver: engine.resolver,
  options: QueryOptions(
    select: ['orders.id', 'customers.name'],
    from: 'orders',
  ),
);

// Print the full compilation summary
print(compiled.summary);
// → CompiledQuery for "orders"
//     Compiled at: 2026-06-02T10:00:00.000
//     JOIN chain (1 nodes):
//       orders → customers (customers)
//     SQL template:
//       SELECT [orders].[id], [customers].[name]
//       FROM [orders]
//       INNER JOIN [customers] AS [customers]
//           ON [orders].[customer_id] = [customers].[id]
```

---

## JOIN Path Cache Debug

```dart
// Access the cache key format
final key = JoinPathCache.buildKey('orders', {'customers', 'products'});
// → 'orders|customers|products'  (sorted for stability)

// Inspect whether a path is cached
final cached = db.joinPathCache.get(key);
if (cached != null) {
  print('Cached path has ${cached.length} JOIN nodes');
}
```

---

## Performance Tips

1. **Enable caching** (default: `joinPathCacheSize: 1000`) — cache hits skip
   the entire BFS computation.
2. **Use `previewSql`** to verify generated SQL in development before
   deploying to production.
3. **Monitor hit ratio** — a low hit ratio may indicate overly varied query
   shapes; consider caching at a higher level.
4. **Disable `debugSql` in production** — the formatted report includes
   SQL string copies that add allocation overhead.
