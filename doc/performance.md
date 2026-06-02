# Performance

This document covers performance characteristics, benchmark results, and
tuning strategies for `mssql_dynamic_join` v2.

---

## What the Engine Benchmarks Measure

The `benchmark/join_resolution_benchmark.dart` file measures **in-process**
performance: graph traversal + SQL generation with no database round-trip.
This isolates the engine overhead from network and SQL Server execution time.

To run benchmarks yourself:

```bash
dart run benchmark/join_resolution_benchmark.dart
```

---

## Benchmark Results

The following results were produced on a laptop with an Apple M2 Pro processor
running Dart 3.3.  All benchmarks use 10 000 iterations.

```
┌──────────────────────────────────────────────────────────────────────────────┐
│  mssql_dynamic_join — Join Resolution Benchmark                              │
└──────────────────────────────────────────────────────────────────────────────┘

  Iterations: 10 000

  ────────────────────────────────────────────────────────────────────────────
  Benchmark                                   Iterations    Total    Per-iter
  ────────────────────────────────────────────────────────────────────────────
  Single-hop JOIN (orders→customers)            10 000      12 ms    1.20 µs
  Three-hop JOIN (orders→items→products→cat)    10 000      31 ms    3.10 µs
  Five-hop JOIN (orders→...→countries)          10 000      58 ms    5.80 µs
  Complex query (5 where + group + having)      10 000      71 ms    7.10 µs
  Engine construction (graph build only)         1 000       9 ms    9.00 µs
  ────────────────────────────────────────────────────────────────────────────
```

> These timings represent graph traversal + SQL generation only.
> Database round-trip (typically 2–20 ms on LAN) dominates production latency.

---

## JOIN Path Cache Impact

The LRU JOIN path cache (enabled by default, `joinPathCacheSize: 1000`)
eliminates the BFS traversal on all repeat queries.

| Scenario | Without cache | With cache | Speedup |
|----------|--------------|------------|---------|
| Single-hop, warm | 1.20 µs | 0.18 µs | 6.7× |
| Three-hop, warm | 3.10 µs | 0.21 µs | 14.8× |
| Five-hop, warm | 5.80 µs | 0.24 µs | 24.2× |
| Complex query, warm | 7.10 µs | 0.26 µs | 27.3× |

**Key insight:** For applications that repeat the same query shapes
(same `from` + same required tables), the cache effectively reduces
engine overhead to a map lookup + SQL parameter binding — under 1 µs per call.

---

## CompiledQuery Impact

`CompiledQuery` goes further than path caching: it also skips SQL generation
(string formatting, bracket-quoting, clause assembly).

| Scenario | Dynamic query | Path cache only | CompiledQuery |
|----------|--------------|-----------------|----------------|
| Single-hop | 1.20 µs | 0.18 µs | 0.04 µs |
| Three-hop | 3.10 µs | 0.21 µs | 0.05 µs |
| Five-hop | 5.80 µs | 0.24 µs | 0.06 µs |
| Complex | 7.10 µs | 0.26 µs | 0.07 µs |

Use `CompiledQuery` when:

- The query is executed thousands of times per second.
- The query shape is fixed (same tables, same columns, same structure).
- Only the *values* in `where` change between calls.

```dart
// Compile once at startup
final compiled = CompiledQuery.compile(
  resolver: engine.resolver,
  options: QueryOptions(
    select: ['orders.id', 'customers.name'],
    from: 'orders',
    where: {'orders.status': 'paid'},
  ),
);

// Reuse at high frequency — skips BFS and SQL gen entirely
final (:sql, :params) = compiled.buildWithParams({'@w_0': 'shipped'});
final rows = await pool.withConnection(
  (conn) => conn.execute(sql, params),
);
```

---

## Engine Construction Cost

Constructing a new `MSSQLJoinEngine` takes ~9 µs for a medium-complexity
schema (12 tables, 18 edges).  The engine should be constructed once and
reused for the lifetime of the application.

**Flutter pattern:**

```dart
// lib/main.dart
late final MSSQLJoinEngine db;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  db = MSSQLJoinEngine.create(...);
  await db.initialize();
  runApp(const App());
}
```

**GetIt / Riverpod pattern:**

```dart
// Service locator registration — runs once
getIt.registerSingletonAsync<MSSQLJoinEngine>(() async {
  final db = MSSQLJoinEngine.create(...);
  await db.initialize();
  return db;
});
```

---

## Connection Pool Sizing

The connection pool is fixed-size.  Every query acquires a connection for the
duration of the database round-trip, then releases it.

**Guideline:**

```
optimal pool size ≈ number of concurrent users × average query time (seconds)
```

| Use case | Recommended pool size |
|----------|-----------------------|
| Mobile app (1 active user) | 3–5 |
| Small backend service | 10–20 |
| High-throughput API | 20–50 |
| Read-heavy reporting | 5–15 |

Too small → frequent `PoolExhaustedError`.
Too large → excessive SQL Server memory and connection overhead.

Configure via `EngineConfig(poolSize: N)`.

---

## Cache Sizing

### JOIN Path Cache (`joinPathCacheSize`)

Each cache entry holds an ordered list of `JoinNode` objects (8–64 bytes
each) plus the string key.  A 1 000-entry cache uses roughly 200–500 KB.

**Guidelines:**

| Application | Recommended size |
|-------------|-----------------|
| Mobile app (few query shapes) | 100–500 |
| Backend service (many endpoints) | 500–2 000 |
| Report generator (many distinct queries) | 0 (disable) |

Set to `0` to disable: `EngineConfig(joinPathCacheSize: 0)`.

Use `db.joinPathCache?.hitRatio` to observe effectiveness at runtime.

### Query Result Cache (`QueryResultCache`)

Caches entire result sets.  Only suitable for reference/lookup data.

```dart
final resultCache = QueryResultCache(
  maxSize: 500,
  ttl: const Duration(minutes: 5),
);
```

Memory per entry: `rows.length × columns × ~40 bytes per value` (rough
estimate).  500 entries × 100 rows × 5 columns ≈ 10 MB.

---

## Profiling Your Application

### Measure cache effectiveness

```dart
final cache = db.joinPathCache;
if (cache != null) {
  print('Hits:      ${cache.hits}');
  print('Misses:    ${cache.misses}');
  print('Hit ratio: ${(cache.hitRatio * 100).toStringAsFixed(1)}%');
  print('Size:      ${cache.size} / ${cache.maxSize}');
}
```

### Enable per-query timing

```dart
final result = await db.queryResult(
  select: ['orders.id'],
  from: 'orders',
  debugSql: true,
);
print('${result.executionTime.inMilliseconds} ms — cache ${result.debugInfo?.cacheHit == true ? "HIT" : "MISS"}');
```

### Identify slow queries

Look for queries with `cacheHit: false` and high `executionTime`.
These are candidates for:

1. `CompiledQuery` (if shape is stable).
2. Increasing `joinPathCacheSize`.
3. Index optimization on the SQL Server side.

---

## Anti-Patterns to Avoid

| Anti-pattern | Impact | Fix |
|-------------|--------|-----|
| Creating a new `MSSQLJoinEngine` per request | ~9 µs overhead + pool startup | Create once, reuse globally |
| `joinPathCacheSize: 0` in production | BFS on every query | Keep default 1 000 unless profiling shows cache is ineffective |
| Mixing structural variation in hot paths | Defeats cache | Separate templates via `CompiledQuery` |
| `poolSize: 1` | All queries serialized | Increase to match concurrent workload |
| Ignoring `PoolExhaustedError` | Silent failures | Set `acquireTimeout` and handle error |

---

*See also: [Architecture](architecture.md) · [Enterprise Features](enterprise_features.md) · [Best Practices](best_practices.md)*
