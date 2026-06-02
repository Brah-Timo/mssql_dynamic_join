# API Reference

Complete reference for all public classes, methods, and properties in
`mssql_dynamic_join` v2.0.0.

**Navigation**

| Section | Classes |
|---------|---------|
| [Engine](#mssqljoinengine) | `MSSQLJoinEngine`, `EngineConfig` |
| [Fluent Builder](#querybuilder) | `QueryBuilder`, `QueryBuilderExtension` |
| [Relations](#relation--jointype) | `Relation`, `JoinType` |
| [Graph & Resolution](#joingraph) | `JoinGraph`, `JoinResolver`, `JoinPathCache` |
| [SQL Generation](#sqlbuilder) | `SqlBuilder`, `AliasManager`, `TableExtractor` |
| [Compiled Queries](#compiledquery) | `CompiledQuery` |
| [Results & Debug](#queryresult) | `QueryResult`, `QueryDebugInfo`, `QueryOptions` |
| [Aggregates](#aggregate-dsl) | `Aggregate` + factory functions |
| [Conditions](#condition-factories) | `SqlCondition` hierarchy + factories |
| [Connection](#connectionpool) | `ConnectionPool`, `MssqlDriverAdapter`, `TransactionAdapter` |
| [Transactions](#transactionscope) | `TransactionScope` |
| [Resilience](#retrypolicy) | `RetryPolicy`, `CircuitBreaker` |
| [Caching](#queryresultcache) | `QueryResultCache` |
| [Schema & Security](#schemaregistry) | `SchemaRegistry`, `IdentifierValidator` |
| [Exceptions](#exceptions) | All exception types |
| [Helpers](#helpers) | `SqlLogger`, `TypeConverter`, `ParamInjector` |

---

## MSSQLJoinEngine

The primary public entry point. Manages the connection pool, relation graph,
and all query pipelines.

### Constructors

```dart
MSSQLJoinEngine({
  required EngineConfig config,
  required MssqlDriverAdapter Function() adapterFactory,
})
```

```dart
MSSQLJoinEngine.create({
  required String connectionString,
  required Map<String, Map<String, Relation>> relations,
  int poolSize = 5,
  Duration connectionTimeout = const Duration(seconds: 15),
  bool debugSql = false,
  int joinPathCacheSize = 1000,
  bool autoReverseRelations = true,
  MssqlDriverAdapter Function()? adapterFactory,
  SchemaRegistry? schema,
  RetryPolicy? retryPolicy,
  CircuitBreaker? circuitBreaker,
})
```

### Lifecycle

| Method | Returns | Description |
|--------|---------|-------------|
| `initialize()` | `Future<void>` | Opens the connection pool; must be called before any query |
| `dispose()` | `Future<void>` | Releases all pool connections; call in widget `dispose()` |
| `isInitialized` | `bool` | `true` after `initialize()` succeeds |

### Query Methods

| Method | Returns | Description |
|--------|---------|-------------|
| `query({select, from, where, groupBy, orderBy, having, limit, offset, debugSql})` | `Future<List<Map<String,dynamic>>>` | Full SELECT pipeline |
| `queryResult({...same as query...})` | `Future<QueryResult>` | Same as `query()` with rich metadata |
| `first({select, from, where, orderBy, debugSql})` | `Future<Map<String,dynamic>?>` | First matching row or `null` |
| `count({from, where, debugSql})` | `Future<int>` | `COUNT(*)` result |
| `exists({from, where, debugSql})` | `Future<bool>` | `true` if any row matches |
| `paginate({select, from, orderBy, where, page, pageSize, debugSql})` | `Future<List<Map<String,dynamic>>>` | 1-based keyset pagination |
| `rawQuery(sql, [params])` | `Future<List<Map<String,dynamic>>>` | Execute raw T-SQL |
| `previewSql({select, from, where, groupBy, orderBy, having, limit, offset})` | `String` | Generate SQL without connecting |
| `transaction(callback)` | `Future<T>` | Run callback in a DB transaction |
| `from(tableName)` | `QueryBuilder` | Entry point for fluent builder (via extension) |

### Pool Status

| Property | Type | Description |
|----------|------|-------------|
| `availableConnections` | `int` | Free slots in the pool |
| `busyConnections` | `int` | Currently acquired connections |
| `registeredTables` | `Set<String>` | All tables in the relation graph |
| `joinPathCache` | `JoinPathCache?` | The LRU path cache (null if disabled) |

---

## EngineConfig

Immutable configuration bundle. Pass to `MSSQLJoinEngine(config: ...)`.

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `connectionString` | `String` | required | ADO.NET-style connection string |
| `relations` | `Map<String, Map<String, Relation>>` | required | Table relation map |
| `poolSize` | `int` | `5` | Max concurrent connections |
| `connectionTimeout` | `Duration` | `15s` | Per-connection open timeout |
| `acquireTimeout` | `Duration` | `30s` | Max wait for a free pool slot |
| `debugSql` | `bool` | `false` | Log all generated SQL globally |
| `joinPathCacheSize` | `int` | `1000` | LRU path cache max entries (`0` = off) |
| `autoReverseRelations` | `bool` | `true` | Auto-generate reverse JOIN edges |
| `schema` | `SchemaRegistry?` | `null` | Optional column allow-list registry |
| `retryPolicy` | `RetryPolicy?` | `null` | Automatic retry on transient failures |
| `circuitBreaker` | `CircuitBreaker?` | `null` | Fail-fast circuit breaker |

`EngineConfig.validate()` is called automatically by the engine and throws
`ArgumentError` for invalid combinations (e.g. `poolSize < 1`).

---

## QueryBuilder

Immutable, fluent query builder. Created via `db.from('table')`.

### Builder Methods (all return a new `QueryBuilder`)

| Method | Description |
|--------|-------------|
| `select(List<String> columns)` | Set the SELECT column list |
| `addSelect(List<String> columns)` | Append columns to existing SELECT list |
| `where(Map<String,dynamic> conditions)` | Set WHERE conditions |
| `andWhere(Map<String,dynamic> conditions)` | Merge additional WHERE conditions |
| `groupBy(List<String> columns)` | Set GROUP BY columns |
| `orderBy(List<String> columns)` | Set ORDER BY columns (support `'col DESC'`) |
| `having(Map<String,dynamic> conditions)` | Set HAVING conditions |
| `limit(int n)` | Set row limit |
| `offset(int n)` | Set row offset (requires `orderBy`) |
| `page(int page, {int pageSize = 25})` | Convenience: sets `limit` + `offset` from 1-based page |
| `debug({bool enabled = true})` | Enable per-query SQL debug logging |

### Execution Methods

| Method | Returns | Description |
|--------|---------|-------------|
| `fetch()` | `Future<List<Map<String,dynamic>>>` | Execute and return all rows |
| `fetchFirst()` | `Future<Map<String,dynamic>?>` | Execute and return first row or null |
| `fetchCount()` | `Future<int>` | Execute and return row count |
| `fetchExists()` | `Future<bool>` | Execute and return true if any row matches |
| `toSql()` | `String` | Preview generated SQL without executing |
| `toOptions()` | `QueryOptions` | Convert builder state to `QueryOptions` |

### Example

```dart
final baseQuery = db.from('orders')
    .select(['orders.id', 'customers.name', 'orders.total']);

// Reuse base — immutable, safe to fork
final paid    = await baseQuery.where({'orders.status': 'paid'}).fetch();
final pending = await baseQuery.where({'orders.status': 'pending'}).fetch();

// Preview SQL first
print(baseQuery.where({'orders.status': 'paid'}).toSql());
```

---

## Relation / JoinType

### `Relation`

```dart
Relation(
  String targetTable,
  String foreignKey,
  String referencedKey, {
  JoinType joinType = JoinType.inner,
  int priority = 0,
})
```

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `targetTable` | `String` | required | Table being joined to |
| `foreignKey` | `String` | required | Column on the source table |
| `referencedKey` | `String` | required | Column on the target table |
| `joinType` | `JoinType` | `JoinType.inner` | JOIN type |
| `priority` | `int` | `0` | Disambiguation priority (higher wins) |

Helper: `rel.withJoinType(JoinType.left)` — returns a copy with a different join type.

### `JoinType`

| Value | Generated SQL |
|-------|---------------|
| `JoinType.inner` | `INNER JOIN` |
| `JoinType.left` | `LEFT JOIN` |
| `JoinType.right` | `RIGHT JOIN` |
| `JoinType.fullOuter` | `FULL OUTER JOIN` |

---

## JoinGraph

Directed adjacency-list graph holding all declared relations plus any
auto-generated reverse edges.

```dart
JoinGraph graph = JoinGraph()
  ..build(relations, autoReverseRelations: true);
```

| Member | Type | Description |
|--------|------|-------------|
| `build(relations, {autoReverseRelations: true})` | `void` | Populate the graph from the relations map |
| `hasAutoReverseRelations` | `bool` | `true` when reverse edges were generated |
| `outgoingEdges(table)` | `List<(String alias, Relation rel)>` | Forward edges from `table` |
| `allEdgesTo(table)` | `List<(String alias, Relation rel)>` | Incoming edges into `table` |
| `registeredTables` | `Set<String>` | All table names in the graph |
| `isBuilt` | `bool` | `true` after `build()` has been called |

**Reverse edge naming:** auto-reverse creates a synthetic logical alias
`_rev_${alias}_${sourceTable}` so it never collides with user-declared aliases.

---

## JoinResolver

BFS-based resolver that finds the shortest JOIN path through the graph.

```dart
final resolver = JoinResolver(graph, cache: joinPathCache);
```

| Method / Property | Description |
|-------------------|-------------|
| `JoinResolver(graph, {JoinPathCache? cache})` | Constructor |
| `resolve({rootTable, requiredTables, aliasManager})` | Run BFS; returns ordered `List<JoinNode>` |
| `findAmbiguousPaths(rootTable, targetTable)` | Returns all equal-length paths as `List<List<JoinNode>>` |
| `validateNoAmbiguousPaths(rootTable, requiredTables)` | Throws `AmbiguousJoinPathError` if unresolvable ambiguity exists |

**Bridge nodes:** When BFS detects an intermediate table that forms the
only connection to another required table (a bridge node), it is automatically
included even if not listed in `select`/`where`.

---

## JoinPathCache

LRU cache for resolved JOIN paths. Configured via
`EngineConfig(joinPathCacheSize: N)`.

| Member | Type | Description |
|--------|------|-------------|
| `JoinPathCache({int maxSize = 1000})` | constructor | `maxSize: 0` disables the cache |
| `get(key)` | `List<JoinNode>?` | Returns cached nodes; `null` on miss; moves to MRU |
| `put(key, nodes)` | `void` | Stores path; evicts LRU when full |
| `clear()` | `void` | Remove all entries |
| `invalidate(tableName)` | `void` | Remove all entries whose key contains `tableName` |
| `hits` | `int` | Successful lookups since last `resetStats()` |
| `misses` | `int` | Failed lookups since last `resetStats()` |
| `lookups` | `int` | `hits + misses` |
| `hitRatio` | `double` | `hits / lookups` in `[0.0, 1.0]` |
| `size` | `int` | Current number of cached entries |
| `resetStats()` | `void` | Zero hit/miss counters without clearing data |
| `JoinPathCache.buildKey(root, required)` | `String` | Static key builder: `'root\|sorted\|tables'` |

---

## SqlBuilder

Generates bracket-quoted T-SQL SELECT statements.

```dart
final (:sql, :params) = SqlBuilder(
  options: queryOptions,
  joinNodes: joinNodes,
  rootTable: 'orders',
).build();
```

`build()` returns a Dart 3 named record `({String sql, Map<String,dynamic> params})`.

All identifiers are wrapped in `[brackets]`. All values become named
parameters (`@w_0`, `@h_1`, etc.) — nothing is interpolated.

---

## AliasManager

Generates unique SQL table aliases.

| Method | Returns | Description |
|--------|---------|-------------|
| `register(tableName)` | `String` | First call → `tableName`; subsequent → `tableName_2`, `tableName_3`, … |
| `aliases` | `Map<String, List<String>>` | All registered aliases |
| `aliasFor(tableName)` | `String?` | First registered alias for this table |

> **Non-idempotent:** Calling `register('orders')` twice returns `'orders'`
> and `'orders_2'` respectively. This is intentional for self-join support.

---

## CompiledQuery

Pre-compiled query that runs BFS + SQL generation once and reuses the
result for high-throughput execution.

```dart
final compiled = CompiledQuery.compile(
  resolver: engine.resolver,
  options: QueryOptions(
    select: ['orders.id', 'customers.name'],
    from: 'orders',
    where: {'orders.status': 'paid'},
  ),
);

final (:sql, :params) = compiled.buildWithParams({'@w_0': 'shipped'});
```

| Member | Type | Description |
|--------|------|-------------|
| `CompiledQuery.compile({resolver, options})` | `CompiledQuery` | Static factory — runs full pipeline once |
| `joinNodes` | `List<JoinNode>` | Frozen JOIN chain |
| `sqlTemplate` | `String` | SQL with stable parameter placeholders |
| `defaultParams` | `Map<String,dynamic>` | Parameters from compile-time values |
| `rootTable` | `String` | The FROM table |
| `sourceOptions` | `QueryOptions` | Snapshot of the options used at compile time |
| `compiledAt` | `DateTime` | When the compilation ran |
| `buildWithParams([overrideParams])` | `({String sql, Map<String,dynamic> params})` | Merge overrides over defaults |
| `summary` | `String` | Human-readable diagnostic dump |

**Performance benefit:** `CompiledQuery` is 3-10× faster than dynamic queries
for queries that are executed repeatedly at high throughput. See
[performance.md](performance.md) for benchmark data.

---

## QueryResult

Returned by `queryResult()`. Wraps rows plus execution metadata.

| Property | Type | Description |
|----------|------|-------------|
| `rows` | `List<Map<String,dynamic>>` | Query results |
| `rowCount` | `int` | `rows.length` |
| `isEmpty` | `bool` | `rows.isEmpty` |
| `firstOrNull` | `Map<String,dynamic>?` | First row or null |
| `executedSql` | `String` | The generated SQL string |
| `boundParams` | `Map<String,dynamic>` | The parameter map used |
| `executionTime` | `Duration` | Total round-trip including pool acquire |
| `debugInfo` | `QueryDebugInfo?` | Rich debug report (non-null when `debugSql: true`) |

---

## QueryDebugInfo

Rich per-query diagnostic object, produced when `debugSql: true`.

| Property | Type | Description |
|----------|------|-------------|
| `sql` | `String` | Generated SQL |
| `params` | `Map<String,dynamic>` | Bound parameters |
| `joinNodes` | `List<JoinNode>` | Resolved JOIN chain |
| `executionTime` | `Duration` | Total execution time |
| `cacheHit` | `bool` | Whether JOIN path came from cache |
| `rootTable` | `String` | The FROM table |
| `rowCount` | `int` | Number of rows returned |
| `report` | `String` | Formatted multi-line debug report |

```
══════════════════════════════════════════════════════════════
MSSQL DYNAMIC JOIN — Query Debug Report
══════════════════════════════════════════════════════════════

JOIN PATH:
  orders → order_items → products

CACHE: HIT

SQL:
  SELECT [orders].[id], [products].[name]
  FROM [orders]
  INNER JOIN [order_items] AS [order_items]
      ON [orders].[order_id] = [order_items].[order_id]
  INNER JOIN [products] AS [products]
      ON [order_items].[product_id] = [products].[id]

PARAMETERS:
  (none)

EXECUTION: 8 ms
ROWS: 42
══════════════════════════════════════════════════════════════
```

---

## QueryOptions

Immutable query specification bag.

```dart
QueryOptions({
  required List<String> select,
  required String from,
  Map<String,dynamic>? where,
  List<String>? groupBy,
  List<String>? orderBy,
  Map<String,dynamic>? having,
  int? limit,
  int? offset,
  bool debugSql = false,
})
```

`QueryOptions.copyWith({...})` returns a modified copy.

---

## Aggregate DSL

Factory functions that build T-SQL aggregate expressions without raw strings.

### Factory Functions

| Function | Generated SQL fragment | Notes |
|----------|------------------------|-------|
| `sum(expr, {as})` | `SUM([t].[col])` | |
| `avg(expr, {as})` | `AVG([t].[col])` | |
| `count(expr, {as})` | `COUNT(*)` or `COUNT([t].[col])` | Pass `'*'` for COUNT(*) |
| `min(expr, {as})` | `MIN([t].[col])` | |
| `max(expr, {as})` | `MAX([t].[col])` | |
| `stdev(expr, {as})` | `STDEV([t].[col])` | Population standard deviation |
| `variance(expr, {as})` | `VAR([t].[col])` | Population variance |

### `Aggregate` Instance Members

| Member | Type | Description |
|--------|------|-------------|
| `as(String alias)` | `Aggregate` | Returns copy with SQL alias |
| `distinct()` | `Aggregate` | Returns copy with `DISTINCT` inside function call |
| `sql` | `String` | Full SELECT expression: `SUM([t].[col]) AS [alias]` |
| `havingRef` | `String` | Bare function without alias: `SUM([t].[col])` |
| `resultKey` | `String` | Alias name, or `havingRef` if no alias set |

### Example

```dart
select: [
  'customers.city',
  sum('order_items.amount').as('revenue').sql,
  count('*').sql,
  avg('products.price', as: 'avg_price').sql,
],
having: {
  sum('order_items.amount').havingRef: gt(5000),
},
```

---

## Condition Factories

All condition factory functions return `SqlCondition` subtypes. Pass them as
values in `where` and `having` maps.

| Factory | SQL fragment | Notes |
|---------|-------------|-------|
| `gt(value)` | `> @p` | |
| `lt(value)` | `< @p` | |
| `gte(value)` | `>= @p` | |
| `lte(value)` | `<= @p` | |
| `neq(value)` | `<> @p` | |
| `like(pattern)` | `LIKE @p` | `%` wildcards supported |
| `notLike(pattern)` | `NOT LIKE @p` | |
| `between(start, end)` | `BETWEEN @a AND @b` | Works with `DateTime`, `num` |
| `notNull` | `IS NOT NULL` | Constant (not a function) |
| `null` (Dart `null`)  | `IS NULL` | Pass Dart `null` as the value |
| `List<dynamic>` | `IN (@p0, @p1, …)` | Empty list → `1=0` (matches nothing) |

### `SqlCondition` Sealed Hierarchy

```
SqlCondition (sealed)
├── ComparisonCondition  (gt, lt, gte, lte, neq)
├── LikeCondition        (like, notLike)
├── BetweenCondition     (between)
├── NullCondition        (notNull constant)
└── InCondition          (List values)
```

---

## ConnectionPool

Fixed-size pool of `MssqlDriverAdapter` connections.

| Member | Description |
|--------|-------------|
| `ConnectionPool({required factory, size, acquireTimeout, connectionTimeout})` | Constructor |
| `acquire()` | `Future<MssqlDriverAdapter>` — blocks until a connection is free |
| `release(adapter)` | Return adapter to pool |
| `withConnection(callback)` | Acquire → callback → release (always releases) |
| `dispose()` | Close all connections |
| `available` | Free slot count |
| `busy` | Acquired connection count |
| `size` | Total pool size |

Throws `PoolExhaustedError` when `acquireTimeout` elapses with no free slots.

---

## MssqlDriverAdapter / TransactionAdapter

### `MssqlDriverAdapter` (abstract interface)

```dart
abstract interface class MssqlDriverAdapter {
  Future<List<Map<String,dynamic>>> execute(String sql, Map<String,dynamic> params);
  Future<int> executeNonQuery(String sql, Map<String,dynamic> params);
  Future<void> open(String connectionString, {Duration? timeout});
  Future<void> close();
}
```

### `TransactionAdapter` (extends `MssqlDriverAdapter`)

```dart
abstract interface class TransactionAdapter implements MssqlDriverAdapter {
  Future<void> beginTransaction();
  Future<void> commit();
  Future<void> rollback();
  Future<void> savepoint(String name);
  Future<void> releaseSavepoint(String name);
  Future<void> rollbackToSavepoint(String name);
}
```

Implement `TransactionAdapter` to enable `engine.transaction(...)`.

---

## TransactionScope

Passed to the callback in `engine.transaction(callback)`.

| Method | Returns | Description |
|--------|---------|-------------|
| `execute(sql, params)` | `Future<List<Map>>` | SELECT within the transaction |
| `executeNonQuery(sql, params)` | `Future<int>` | INSERT/UPDATE/DELETE within the transaction |
| `savepoint(name)` | `Future<void>` | Create a named savepoint |
| `releaseSavepoint(name)` | `Future<void>` | Release a savepoint |
| `rollbackToSavepoint(name)` | `Future<void>` | Roll back to a savepoint |
| `isCommitted` | `bool` | Whether the transaction has been committed |
| `isRolledBack` | `bool` | Whether the transaction has been rolled back |

The transaction is committed automatically when the callback returns normally,
and rolled back automatically when the callback throws.

---

## RetryPolicy

Exponential back-off with jitter for transient failures.

```dart
RetryPolicy({
  int maxAttempts = 3,
  Duration baseDelay = const Duration(milliseconds: 200),
  Duration maxDelay = const Duration(seconds: 5),
  Set<Type> retryOn = const {},
  bool rethrowOnExhaustion = true,
})
```

| Parameter | Default | Description |
|-----------|---------|-------------|
| `maxAttempts` | `3` | Total attempts including first try |
| `baseDelay` | `200ms` | Base interval before back-off |
| `maxDelay` | `5s` | Cap on computed delay |
| `retryOn` | `{}` (all) | Only retry these exception types; empty = retry all |
| `rethrowOnExhaustion` | `true` | Rethrow last exception after all attempts fail |

**Delay formula:** `min(baseDelay × 2^attempt, maxDelay) + jitter`
where jitter is a random value up to 20% of the computed delay.

| Constant | Description |
|----------|-------------|
| `RetryPolicy.noRetry` | Pre-built policy with `maxAttempts: 1` (no retries) |

`policy.execute(() => operation())` — runs operation with retry logic.

---

## CircuitBreaker

3-state finite state machine protecting against cascading failures.

```dart
CircuitBreaker({
  int failureThreshold = 5,
  Duration resetTimeout = const Duration(seconds: 30),
  int halfOpenProbeCount = 2,
})
```

| Parameter | Default | Description |
|-----------|---------|-------------|
| `failureThreshold` | `5` | Consecutive failures before OPEN |
| `resetTimeout` | `30s` | Time in OPEN before transitioning to HALF-OPEN |
| `halfOpenProbeCount` | `2` | Consecutive successes in HALF-OPEN to close |

### State Machine

```
   CLOSED ──(failures >= threshold)──► OPEN
     ▲                                    │
     │                   (resetTimeout elapsed)
     │                                    ▼
     └──(probes succeed)──── HALF-OPEN ◄──┘
                                 │
                         (probe fails)
                                 ▼
                              OPEN
```

| Property / Method | Description |
|-------------------|-------------|
| `state` | Current `CircuitState` (`closed`, `open`, `halfOpen`) |
| `isOpen` | `true` when circuit is open (fail-fast) |
| `isClosed` | `true` when circuit is closed (normal) |
| `consecutiveFailures` | Failure count since last success |
| `execute(operation)` | Run operation; throws `CircuitOpenError` when open |
| `reset()` | Manually close the circuit |

---

## QueryResultCache

TTL + LRU cache for complete query row sets.

```dart
QueryResultCache({
  int maxSize = 500,
  Duration ttl = const Duration(minutes: 5),
})
```

| Member | Type | Description |
|--------|------|-------------|
| `get(key)` | `List<Map>?` | Cached rows or null on miss/expiry |
| `put(key, rows)` | `void` | Store rows; evicts LRU when full |
| `clear()` | `void` | Remove all entries |
| `invalidate(pattern)` | `void` | Remove entries whose key matches pattern |
| `hits` | `int` | Successful lookups |
| `misses` | `int` | Failed lookups |
| `evictions` | `int` | LRU or TTL evictions |
| `size` | `int` | Current entry count |

---

## SchemaRegistry

Optional compile-time table/column allow-list registry.

```dart
SchemaRegistry({
  required Map<String, List<String>> tables,
})
```

| Method | Returns | Throws | Description |
|--------|---------|--------|-------------|
| `validateTable(table)` | `void` | `QueryBuildError` | Assert table is registered |
| `validateColumn(table, column)` | `void` | `QueryBuildError` | Assert column belongs to table |
| `validateRef(tableColumn)` | `void` | `QueryBuildError` | Validate `'table.column'` reference |
| `columnsForTable(table)` | `List<String>?` | — | Registered columns or null |
| `tablesForColumn(column)` | `Set<String>` | — | Tables that contain this column |
| `tableNames` | `Set<String>` | — | All registered table names |
| `columnCount` | `int` | — | Total columns across all tables |
| `tableCount` | `int` | — | Number of registered tables |

---

## IdentifierValidator

Static utility for SQL injection prevention through identifier validation.

```dart
// All methods are static — do not instantiate
IdentifierValidator.validate(identifier, [allowedIdentifiers]);
IdentifierValidator.escape(identifier);        // → '[identifier]'
IdentifierValidator.validateAndEscape(identifier, [allowed]);
IdentifierValidator.isValid(identifier);       // bool, no throw
```

| Method | Description |
|--------|-------------|
| `validate(id, [allowed])` | Throws `QueryBuildError` if unsafe or not in allow-list |
| `escape(id)` | Returns `[id]` without validation |
| `validateAndEscape(id, [allowed])` | Validate then escape in one call |
| `isValid(id)` | Returns `bool` — no exception thrown |

**Safe identifier pattern:** `^[a-zA-Z_][a-zA-Z0-9_$#@]*$`

---

## Exceptions

| Exception class | `implements` | Key fields | Thrown when |
|-----------------|-------------|------------|-------------|
| `JoinResolutionError` | `Exception` | `rootTable`, `unreachableTable` | No BFS path from root to required table |
| `AmbiguousJoinPathError` | `Exception` | `rootTable`, `targetTable`, `competingPaths` | Multiple equal-priority shortest paths exist |
| `QueryBuildError` | `Exception` | `message` | Invalid `QueryOptions`, bad identifier, invalid column reference |
| `ConnectionError` | `Exception` | `message`, `cause` | Database connection failure |
| `PoolExhaustedError` | `Exception` | `timeout`, `poolSize` | All connections busy past `acquireTimeout` |
| `CircuitOpenError` | `ConnectionError` | `openedAt`, `resetTimeout`, `failureThreshold` | Request rejected by open circuit breaker |
| `TransactionNotSupportedError` | `Exception` | `adapterType` | `engine.transaction()` called but adapter doesn't implement `TransactionAdapter` |

---

## Helpers

### `SqlLogger`

Configurable SQL debug logger.

```dart
SqlLogger.override(void Function(String) printer); // redirect in tests
SqlLogger.log(sql, params);                         // prints if debugSql
```

### `TypeConverter`

Normalizes Dart types to MSSQL-compatible values.

| Dart type | Converted to |
|-----------|-------------|
| `bool` | `1` / `0` |
| `DateTime` | ISO-8601 string |
| `Duration` | total seconds as `int` |
| Other | passed through unchanged |

### `ParamInjector`

Fallback literal injector for drivers that don't support named parameters.

```dart
final sql = ParamInjector.inject(sqlTemplate, params);
```

> **Security note:** Always prefer a driver with native parameter binding.
> `ParamInjector` is provided as a compatibility shim only.

---

*See also: [Getting Started](getting_started.md) · [Relations & JOINs](relations_and_joins.md) · [Enterprise Features](enterprise_features.md) · [Security](security.md) · [Migration Guide](migration_guide.md)*
