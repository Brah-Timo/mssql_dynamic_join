# Architecture

This document describes the internal architecture of `mssql_dynamic_join` v2:
the component structure, data flow, and key design decisions.

---

## High-Level Component Map

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                          Public API Surface                                  │
│                                                                              │
│   MSSQLJoinEngine                          QueryBuilder (fluent)             │
│   ├── query()          ├── first()         db.from('orders')                 │
│   ├── queryResult()    ├── count()           .select([...])                  │
│   ├── paginate()       ├── exists()          .where({...})                   │
│   ├── rawQuery()       ├── transaction()     .limit(20)                      │
│   └── previewSql()     └── from()            .fetch()                        │
└────────────────────────────────┬────────────────────────────────────────────┘
                                 │
                    ┌────────────▼────────────┐
                    │     QueryExecutor        │
                    │                          │
                    │  Orchestrates all layers │
                    │  Manages cache tracking  │
                    │  Builds QueryDebugInfo   │
                    └──┬──────────┬───────────┘
                       │          │
           ┌───────────▼──┐  ┌────▼──────────────┐
           │  Graph Layer  │  │  SQL Builder Layer  │
           │               │  │                     │
           │  JoinGraph    │  │  SqlBuilder          │
           │  JoinResolver │  │  ConditionBuilder    │
           │  JoinPathCache│  │  AliasManager        │
           │  TableExtractor   ParamInjector         │
           └──────┬────────┘  └─────────────────────┘
                  │
     ┌────────────▼──────────────────────────┐
     │         Connection Layer               │
     │                                        │
     │  ConnectionPool  MssqlDriverAdapter    │
     │  TransactionAdapter  RetryPolicy       │
     │  CircuitBreaker  TransactionScope      │
     └────────────────────┬──────────────────┘
                          │
               ┌──────────▼──────────┐
               │  Microsoft SQL       │
               │  Server              │
               └──────────────────────┘
```

---

## Data Flow: Single Query Execution

```
db.query(select, from, where, ...)
        │
        ▼
  QueryExecutor.execute(QueryOptions)
        │
        ├─[1]── TableExtractor.extract()
        │          Scans select/where/groupBy/having
        │          Returns Set<String> of required table names
        │
        ├─[2]── JoinPathCache.get(cacheKey)
        │          Cache key: "rootTable|sorted|required|tables"
        │          HIT  → skip BFS, use cached List<JoinNode>
        │          MISS → proceed to BFS
        │
        ├─[3]── JoinResolver.resolve()       [on cache MISS only]
        │          BFS on JoinGraph
        │          Detects bridge tables
        │          Checks for ambiguous paths (AmbiguousJoinPathError)
        │          Returns ordered List<JoinNode>
        │
        ├─[4]── JoinPathCache.put(cacheKey, joinNodes)   [on MISS]
        │
        ├─[5]── SqlBuilder.build()
        │          Generates bracket-quoted T-SQL
        │          Parameterizes all values → @w_0, @w_1, ...
        │          Returns ({String sql, Map<String,dynamic> params})
        │
        ├─[6]── ConnectionPool.acquire()
        │
        ├─[7]── MssqlDriverAdapter.execute(sql, params)
        │
        ├─[8]── ConnectionPool.release()
        │
        └─[9]── Return List<Map<String,dynamic>>
                (+ QueryDebugInfo if debugSql: true)
```

---

## Component Responsibilities

### MSSQLJoinEngine

The **façade** over the entire system. Responsibilities:

- Lifecycle management (`initialize`, `dispose`).
- Routing public API calls to `QueryExecutor` or `ConnectionPool.rawQuery`.
- Holding the `JoinGraph`, `JoinResolver`, `JoinPathCache`, `ConnectionPool`,
  `SchemaRegistry`, `RetryPolicy`, `CircuitBreaker`, and `QueryResultCache`
  as collaborators.
- Exposing the fluent `QueryBuilder` via the `from()` extension method.

### QueryExecutor

The **orchestrator** for a single query pipeline. Responsibilities:

- Accepting `QueryOptions` and driving the table-extraction → BFS → SQL →
  execute → result pipeline.
- Tracking cache hit/miss state for `QueryDebugInfo`.
- Running the `Stopwatch` for execution time measurement.
- Populating `QueryResult` with metadata.
- Two instances: one for preview (no pool) and one for execution (with pool).

### JoinGraph

An **adjacency-list directed graph** over table relations. Responsibilities:

- Storing forward edges (declared by the user) and reverse edges (auto-generated
  when `autoReverseRelations: true`).
- Providing `outgoingEdges(table)` for BFS traversal.
- Providing `allEdgesTo(table)` for reverse lookup.

**Data structure:**

```
_outgoing: Map<String, List<(String alias, Relation)>>
_incoming: Map<String, List<(String alias, Relation)>>
```

Auto-reverse edges use the synthetic alias `_rev_${alias}_${sourceTable}` to
guarantee uniqueness without polluting the user's declared alias namespace.

### JoinResolver

The **BFS engine**. Responsibilities:

- Finding the shortest path from the root table to all required tables.
- Detecting and including bridge nodes (intermediate tables that form the only
  connection between two required tables).
- Detecting ambiguous paths and throwing `AmbiguousJoinPathError`.
- Integrating with `JoinPathCache` for lookup and storage.
- Populating `AliasManager` so SQL aliases are generated.

**BFS algorithm sketch:**

```
queue = [(rootTable, path=[])]
visited = {}

while queue not empty:
  (table, path) = dequeue

  for each outgoing edge (alias, rel) from table:
    target = rel.targetTable
    if target in visited: skip
    
    newPath = path + JoinNode(target, alias, rel)
    
    if target in requiredTables:
      record path, mark required
    
    # bridge-node detection: DFS from target to check if
    # removing it disconnects any other required table
    visitedWithoutCurrent = visited - {table}
    isBridge = !leadsToAnyRequired(target, required, visitedWithoutCurrent)
    
    if target in required or isBridge:
      enqueue (target, newPath)
      mark visited

return ordered, deduplicated join chain
```

### JoinPathCache

An **LRU cache** using Dart's insertion-ordered `LinkedHashMap` semantics.

- **Eviction:** When full (`size >= maxSize`), removes the first key
  (= least-recently-used).
- **Access promotion:** On cache hit, removes the entry and re-inserts it at
  the end (= most-recently-used position).
- **Key format:** `"rootTable|col1|col2|..."` (pipe-separated, required tables
  sorted alphabetically for canonical ordering).

### SqlBuilder

A **T-SQL generator**. Produces fully parameterized, bracket-quoted SELECT
statements. Responsibilities:

- Translating `select`, `from`, `where`, `groupBy`, `having`, `orderBy`,
  `limit`, `offset` from `QueryOptions` into SQL clauses.
- Delegating WHERE/HAVING condition translation to `ConditionBuilder`.
- Using `AliasManager` aliases for all table references.
- Never interpolating user values — always binds to `@w_N` or `@h_N` params.

### ConnectionPool

A **fixed-size semaphore-style pool** of `MssqlDriverAdapter` connections.

- Uses polling (`Future.delayed`) to wait for free slots.
- Throws `PoolExhaustedError` when `acquireTimeout` elapses.
- `withConnection(callback)` guarantees release even on exceptions.

---

## Layered Security Model

```
User Input
    │
    ▼
IdentifierValidator         ← rejects unsafe identifiers at build time
    │
    ▼
SchemaRegistry              ← allow-list: only registered tables/columns
    │
    ▼
ConditionBuilder            ← parameterizes all values → @w_N
    │
    ▼
SqlBuilder                  ← bracket-quotes all identifiers → [table].[col]
    │
    ▼
MssqlDriverAdapter          ← passes (sql, params) to driver native binding
    │
    ▼
SQL Server                  ← executes with server-side parameter binding
```

At no point are user-supplied values interpolated into the SQL string.

---

## Resilience Layer

```
db.query(...)
    │
    ▼
CircuitBreaker.execute()    ← fail-fast when DB is unreachable
    │
    ▼
RetryPolicy.execute()       ← exponential back-off + jitter on transient errors
    │
    ▼
ConnectionPool.acquire()    ← wait for free slot (PoolExhaustedError on timeout)
    │
    ▼
MssqlDriverAdapter.execute() ← actual DB call
```

---

## Pre-Compiled Query Flow

```
CompiledQuery.compile(resolver, options)
    │
    ├── TableExtractor.extract()         [once]
    ├── JoinResolver.resolve()           [once]
    ├── SqlBuilder.build()               [once]
    └── Returns CompiledQuery (frozen)

─── later, at high frequency ───────────────────────────────

compiled.buildWithParams({'@w_0': newValue})
    │
    └── Returns (sql: sqlTemplate, params: merged)
         ↓
    pool.acquire() → adapter.execute(sql, params) → pool.release()
```

---

## Key Design Decisions

### 1. Immutable `QueryOptions`

`QueryOptions` and `QueryBuilder` are immutable.  Builders return new
instances on every method call.  This makes partial builders safe to fork and
reuse concurrently without defensive copying.

### 2. Directed Graph with Optional Auto-Reverse

Bidirectional join support is implemented as additional directed edges rather
than an undirected graph, to preserve explicit join-type and priority control
per direction.  Reverse edges are auto-generated at `build()` time so the BFS
algorithm requires no changes.

### 3. Bridge-Node Detection via DFS

After BFS discovers a table, a DFS sub-walk checks whether any required table
is reachable *only* through the current table.  If so, the current table is
a bridge node and must be included in the JOIN chain even if it's not in the
`select` or `where` lists.  This makes multi-hop paths transparent.

### 4. LRU Cache via `LinkedHashMap`

Dart's `Map` preserves insertion order.  Re-inserting on access moves an entry
to the "most recently used" end without additional data structures.  Eviction
removes the first key (least recently used).  This gives O(1) get, put, and
evict — all synchronous because Dart's event loop is single-threaded.

### 5. `final class` and `sealed class` for Correctness

Critical classes (`JoinGraph`, `JoinResolver`, `JoinPathCache`,
`QueryExecutor`, `CompiledQuery`, etc.) are declared `final class` to prevent
accidental subclassing that could break internal invariants.  The
`SqlCondition` hierarchy uses `sealed class` to enable exhaustive pattern
matching in condition builders.

### 6. Named Records for SQL Builder Output

`SqlBuilder.build()` returns `({String sql, Map<String,dynamic> params})` — a
Dart 3 positional record with named fields.  This avoids a dedicated
`SqlBuildResult` class and allows destructuring at the call site:

```dart
final (:sql, :params) = builder.build();
```

---

## Module Dependency Graph

```
mssql_join_engine
    ├── query_executor
    │       ├── join_resolver  ──► join_graph
    │       │       └── join_path_cache
    │       ├── sql_builder
    │       │       ├── condition_builder
    │       │       └── alias_manager
    │       ├── table_extractor
    │       └── query_debug_info
    ├── connection_pool
    │       └── mssql_driver_adapter
    ├── compiled_query
    │       ├── join_resolver
    │       └── sql_builder
    ├── query_builder  (fluent façade over mssql_join_engine)
    ├── transaction_scope ──► transaction_adapter
    ├── query_result_cache
    ├── circuit_breaker
    ├── retry_policy
    └── schema_registry ──► identifier_validator
```

All modules depend **downward** only — no upward or circular dependencies.

---

*See also: [Performance](performance.md) · [Security](security.md) · [API Reference](api_reference.md)*
