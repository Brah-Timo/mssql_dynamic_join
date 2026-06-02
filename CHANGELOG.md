# Changelog

All notable changes to `mssql_dynamic_join` will be documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/)
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [2.0.0] — 2026-06-02

### ⚠️ Breaking Changes

- **`JoinGraph.build()` default behaviour changed** — `autoReverseRelations`
  defaults to `true`.  Existing call sites compile without change, but the
  graph now contains reverse edges by default.  Add
  `autoReverseRelations: false` to restore v1 forward-only behaviour.
- **`AmbiguousJoinPathError` is now thrown** when multiple equal-priority
  shortest JOIN paths exist.  In v1 the engine silently picked an arbitrary
  path.  Assign `Relation(priority: N)` to the preferred path to resolve.

### Added

#### Feature 1 — Bidirectional Relation Resolution

- `JoinGraph.build()` now accepts `autoReverseRelations: bool` (default `true`).
- Auto-generates a reverse edge `B→A` for every declared `A→B` relation,
  using keys swapped: `Relation(sourceTable, rel.referencedKey, rel.foreignKey)`.
- Reverse edges use synthetic alias `_rev_${alias}_${sourceTable}` to avoid
  collisions with user-declared aliases.
- `JoinGraph.hasAutoReverseRelations` property added.
- `JoinGraph.allEdgesTo(table)` method added for reverse-edge inspection.
- `EngineConfig(autoReverseRelations: true)` — engine passes flag through to
  `JoinGraph.build()`.

#### Feature 2 — JOIN Path Caching

- `JoinPathCache` class: LRU cache backed by insertion-ordered `Map`.
  - `get(key)` — hit moves entry to MRU position; returns unmodifiable list.
  - `put(key, nodes)` — evicts LRU entry when full.
  - `clear()` / `invalidate(tableName)` — cache management.
  - Statistics: `hits`, `misses`, `lookups`, `hitRatio`, `size`, `resetStats()`.
  - `buildKey(root, required)` — static canonical key builder.
- `JoinResolver` now accepts optional `{JoinPathCache? cache}` parameter.
  - Cache lookup before BFS; cache store after BFS.
- `QueryExecutor` now accepts optional `JoinPathCache? cache` parameter.
  - Tracks `hitsBefore`/`cacheHit` around `resolve()` call.
- `MSSQLJoinEngine` passes `_cache` to both `QueryExecutor` instances.
- `EngineConfig(joinPathCacheSize: 1000)` — configures LRU size; `0` = off.
- Benchmark results: 6.7×–27.3× speedup on warm cache for 1–5 hop queries.

#### Feature 3 — Ambiguous Path Detection

- `JoinResolver.findAmbiguousPaths(rootTable, targetTable)` — returns all
  equal-length candidate `List<List<JoinNode>>`.
- `JoinResolver.validateNoAmbiguousPaths(rootTable, requiredTables)` — throws
  `AmbiguousJoinPathError` if unresolvable ambiguity is detected.
- `AmbiguousJoinPathError`: fields `rootTable`, `targetTable`, `competingPaths`,
  `message`; human-readable `toString()`.
- `Relation(priority: N)` — higher priority wins when paths have equal length.

#### Feature 4 — Secure Identifier Validation

- `IdentifierValidator` (static utility class):
  - `validate(id, [allowed])` — safe-character pattern check + allow-list check.
  - `escape(id)` — bracket-quotes: `[id]`.
  - `validateAndEscape(id, [allowed])` — validate + escape in one step.
  - `isValid(id)` — non-throwing boolean check.
  - Safe pattern: `^[a-zA-Z_][a-zA-Z0-9_$#@]*$`.
- `SqlBuilder` already used bracket-quoting for all identifiers (v1).
- All values remain parameterized as `@w_N` / `@h_N` (unchanged from v1).

#### Feature 5 — Aggregate Function DSL

- `Aggregate` class with fluent modifiers `.as(alias)` and `.distinct()`.
- Properties: `.sql` (full SELECT expression), `.havingRef` (bare function),
  `.resultKey` (alias or havingRef).
- Factory functions: `sum()`, `avg()`, `count()`, `min()`, `max()`,
  `stdev()`, `variance()`.
- Auto bracket-qualifies `table.column` expressions; passes through `*`.
- `count('*')` generates `COUNT(*)` without bracket-quoting.

#### Feature 6 — Schema Registry

- `SchemaRegistry(tables: Map<String, List<String>>)`.
- `validateTable(table)`, `validateColumn(table, col)`, `validateRef('t.c')`.
- `columnsForTable(table)`, `tablesForColumn(column)`.
- Statistics: `tableNames`, `tableCount`, `columnCount`.
- Integrated with `EngineConfig(schema: registry)`.

#### Feature 7 — Query Compilation Optimization

- `CompiledQuery.compile({resolver, options})` — static factory that runs
  BFS + SQL generation once and stores frozen results.
- `CompiledQuery.buildWithParams([overrides])` — merges overrides over
  default params; returns `({String sql, Map<String,dynamic> params})` record.
- Fields: `joinNodes`, `sqlTemplate`, `defaultParams`, `rootTable`,
  `sourceOptions`, `compiledAt`.
- `summary` getter — human-readable diagnostic dump.
- Benchmark: 3–10× throughput improvement over dynamic queries.

#### Feature 8 — Advanced Debugging

- `QueryDebugInfo` class: `sql`, `params`, `joinNodes`, `executionTime`,
  `cacheHit`, `rootTable`, `rowCount`, `report` (formatted string).
- `QueryExecutor.execute()` now tracks `cacheHit` and populates `debugInfo`
  in `QueryResult` when `options.debugSql == true`.
- `QueryResult.debugInfo` field (`QueryDebugInfo?`) — null when debug is off.

#### Feature 9 — Developer Experience

- `QueryBuilder` — immutable fluent builder: `select`, `addSelect`, `where`,
  `andWhere`, `groupBy`, `orderBy`, `having`, `limit`, `offset`, `page`,
  `debug`.
- Execution methods: `fetch()`, `fetchFirst()`, `fetchCount()`,
  `fetchExists()`, `toSql()`, `toOptions()`.
- `QueryBuilderExtension` on `MSSQLJoinEngine` — adds `db.from(tableName)`.
- `MSSQLJoinEngine.previewSql()` — generate SQL without connecting to DB.
- `MSSQLJoinEngine.first()`, `count()`, `exists()`, `paginate()` shorthand
  methods (documented; were present in v1 but undocumented).

#### Feature 10 — Enterprise Features

- `TransactionScope`: `execute()`, `executeNonQuery()`, `savepoint()`,
  `releaseSavepoint()`, `rollbackToSavepoint()`, `isCommitted`, `isRolledBack`.
- `MSSQLJoinEngine.transaction(callback)` — auto commit/rollback wrapper.
- `RetryPolicy`: `maxAttempts`, `baseDelay`, `maxDelay`, `retryOn`,
  `rethrowOnExhaustion`; exponential back-off with 20% jitter.
  - Constant `RetryPolicy.noRetry`.
- `CircuitBreaker`: 3-state FSM (`closed`→`open`→`half-open`);
  `failureThreshold`, `resetTimeout`, `halfOpenProbeCount`.
  - `state`, `isOpen`, `isClosed`, `consecutiveFailures`, `execute()`, `reset()`.
- `QueryResultCache`: TTL + LRU cache for complete row sets.
  - `maxSize`, `ttl`, `get()`, `put()`, `clear()`, `invalidate()`.
  - Statistics: `hits`, `misses`, `evictions`, `size`.
- `ConnectionPool.withConnection(callback)` — guaranteed release pattern.

#### Feature 11 — Testing

New test files (all passing):

- `bidirectional_resolver_test.dart` — reverse edge generation, `hasAutoReverseRelations`
- `join_path_cache_test.dart` — LRU eviction, hit/miss stats, `invalidate`
- `compiled_query_test.dart` — compile, buildWithParams, summary
- `aggregate_test.dart` — all 7 functions, `.as()`, `.distinct()`, `.havingRef`
- `circuit_breaker_test.dart` — all 3 FSM states, probe success/failure
- `retry_policy_test.dart` — back-off, jitter, `retryOn` filtering
- `schema_registry_test.dart` — validate, lookup, statistics
- `identifier_validator_test.dart` — safe pattern, allow-list, escape
- `query_builder_test.dart` — all builder methods, immutability, `toSql`
- Updated `join_graph_test.dart` — `autoReverseRelations: false` in `setUp`

#### Feature 12 — Documentation

New and rewritten documentation files in `doc/`:

- `getting_started.md` — full setup guide, fluent API, Flutter lifecycle
- `relations_and_joins.md` — bidirectional model, BFS, bridge nodes, ambiguity
- `condition_builders.md` — all condition factories, HAVING, error handling
- `aggregate_dsl.md` — all functions, modifiers, properties, complete SQL example
- `debugging.md` — QueryDebugInfo, cache stats, custom logger, performance tips
- `schema_registry.md` — setup, validation methods, lookup, statistics
- `connection_adapters.md` — custom adapter, MockAdapter, pool config
- `enterprise_features.md` — transactions, retry, circuit breaker, result cache
- `api_reference.md` — (**expanded**) complete class/method/property reference
- `architecture.md` — (**new**) component map, data flow, design decisions
- `performance.md` — (**new**) benchmark tables, cache tuning, pool sizing
- `security.md` — (**new**) injection prevention, identifier validation, checklist
- `best_practices.md` — (**new**) engine lifecycle, modeling, testing patterns
- `migration_guide.md` — (**new**) v1 → v2 step-by-step upgrade guide
- `README.md` — (**rewritten**) reflects all 12 features with examples

### Fixed

- `JoinResolver._runBfs()` — `visitedWithoutCurrent` now correctly excludes
  the current table when running DFS bridge-node detection, preventing false
  bridge detection in symmetric topologies.
- `JoinResolver.resolve()` — registers `rootTable` alias even when
  `requiredTables` is empty (was missing alias registration on early return).
- `QueryExecutor.execute()` — explicit `StateError` guard when pool is null
  (preview executor), preventing NPE if `execute()` is called in preview mode.

---

## [1.0.0] — 2026-06-02

### Added

- `MSSQLJoinEngine` — primary public API with `.create()` factory.
- `JoinGraph` + `JoinResolver` — BFS JOIN path resolution.
- `SqlBuilder` + `ConditionBuilder` — fully parameterized T-SQL generation.
- `ConnectionPool` + `MssqlDriverAdapter` — fixed-size connection pool.
- `AliasManager`, `TableExtractor`, `ParamInjector`, `TypeConverter`.
- `Relation`, `JoinType`, `JoinNode`, `QueryOptions`, `QueryResult`, `EngineConfig`.
- Exceptions: `JoinResolutionError`, `ConnectionError`, `QueryBuildError`,
  `PoolExhaustedError`.
- Condition helpers: `between`, `like`, `notLike`, `gt`, `lt`, `gte`, `lte`,
  `neq`, `notNull`, `null` (IS NULL), `List` (IN).
- `SqlLogger`, `MockAdapter` (test helper).
- Initial `doc/` guides and `example/main.dart`.
- `benchmark/join_resolution_benchmark.dart`.

---

## [Unreleased]

### Planned

- `INSERT` / `UPDATE` / `DELETE` relation-aware DML.
- Schema introspection code generator (reads `INFORMATION_SCHEMA`).
- Subquery and CTE builder.
- `mssql_io` adapter for pure-Dart / Linux environments.
