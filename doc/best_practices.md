# Best Practices

Practical guidance for production use of `mssql_dynamic_join` v2.

---

## Engine Lifecycle

### Create once, reuse everywhere

`MSSQLJoinEngine` is expensive to construct (~9 µs for graph build + pool
init).  Create it once at startup and inject it as a singleton.

```dart
// ✅ Good — one engine for the app's lifetime
final db = MSSQLJoinEngine.create(...);
await db.initialize();

// ❌ Bad — rebuilds graph and pool on every request
Future<List<...>> getOrders() async {
  final db = MSSQLJoinEngine.create(...);
  await db.initialize();
  // ...
}
```

### Always call `dispose()`

Release pool connections when the engine is no longer needed.

```dart
// Flutter widget
@override
void dispose() {
  unawaited(db.dispose());
  super.dispose();
}

// Dart isolate / test teardown
addTearDown(db.dispose);
```

---

## Relation Modeling

### Keep aliases descriptive

Use a short noun that describes the relationship from the source table's
perspective, not the target table name:

```dart
'orders': {
  'customer':  Relation('customers', 'customer_id', 'id'),   // ✅ clear
  'customers': Relation('customers', 'customer_id', 'id'),   // ❌ redundant
  'items':     Relation('order_items', 'order_id', 'order_id'),
},
```

### Assign `JoinType` at declaration time

Choose `LEFT JOIN` when the related row is optional (nullable foreign key).
Use the default `INNER JOIN` when the row is always present.

```dart
'orders': {
  'region': Relation(
    'regions', 'region_id', 'id',
    joinType: JoinType.left,   // ← region is optional
  ),
},
```

### Use `priority` to resolve multi-path schemas

When your schema has multiple paths between two tables, assign a higher
priority to the canonical path so the engine picks it consistently:

```dart
'orders': {
  // Direct canonical path — use this first
  'customer': Relation('customers', 'customer_id', 'id', priority: 10),
  // Alternative via invoices — only used when explicitly requested
  'invoice': Relation('invoices', 'invoice_id', 'id'),
},
```

### Declare `autoReverseRelations: false` when forward-only is intentional

If your schema has asymmetric join semantics and you do not want reverse
traversal, opt out explicitly:

```dart
EngineConfig(
  autoReverseRelations: false,
  ...
)
```

---

## Query Writing

### Qualify all column references

Always use `'table.column'` rather than just `'column'` in `select`, `where`,
`groupBy`, `orderBy`, and `having`.  The engine uses table prefixes to extract
required tables via `TableExtractor`.

```dart
// ✅ Good — engine knows which table each column belongs to
select: ['orders.id', 'customers.name', 'products.price'],
where: {'orders.status': 'paid'},

// ❌ Bad — engine cannot determine required tables
select: ['id', 'name', 'price'],
where: {'status': 'paid'},
```

### Use the fluent builder for complex queries

The fluent builder makes multi-clause queries readable and lets you build
reusable partial queries:

```dart
// Reusable base query
final orderBase = db.from('orders')
    .select(['orders.id', 'customers.name', 'orders.total'])
    .orderBy(['orders.total DESC']);

// Fork for different filters
final paid    = orderBase.where({'orders.status': 'paid'});
final shipped = orderBase.where({'orders.status': 'shipped'});

// Fetch independently
final paidRows    = await paid.fetch();
final shippedRows = await shipped.fetch();
```

### Use `count()` / `exists()` instead of fetching rows

```dart
// ✅ Efficient — COUNT(*) only
final total = await db.count(from: 'orders', where: {'status': 'paid'});

// ✅ Efficient — short-circuit on first match
final hasOverdue = await db.exists(
  from: 'orders',
  where: {'status': 'overdue'},
);

// ❌ Wasteful — fetches all rows just to count them
final allRows = await db.query(select: ['orders.id'], from: 'orders');
final total = allRows.length;
```

### Preview SQL before deploying

During development, use `previewSql()` or `toSql()` to verify the generated
query before running it against a real database:

```dart
print(db.previewSql(
  select: ['customers.city', sum('orders.total').sql],
  from: 'orders',
  groupBy: ['customers.city'],
));

// Or with the fluent builder
print(
  db.from('orders')
    .select(['customers.city', sum('orders.total').sql])
    .groupBy(['customers.city'])
    .toSql(),
);
```

---

## Aggregate Queries

### Use the Aggregate DSL instead of raw SQL strings

```dart
// ✅ Type-safe DSL
select: [
  'customers.city',
  sum('order_items.amount', as: 'revenue').sql,
  count('*').sql,
],
having: {
  sum('order_items.amount').havingRef: gt(5000),
},

// ❌ Raw strings (still works, but no type safety)
select: [
  'customers.city',
  'SUM(order_items.amount) AS revenue',
  'COUNT(*)',
],
having: {
  'SUM(order_items.amount)': gt(5000),
},
```

### Use `.havingRef` as the HAVING key

The `havingRef` property returns the aggregate without the alias, which is
what SQL Server expects in `HAVING`:

```dart
final rev = sum('order_items.amount', as: 'revenue');

// In HAVING, reference the function — not the alias
having: {rev.havingRef: gt(1000)},  // → HAVING SUM([order_items].[amount]) > @h_0
```

---

## Testing

### Use `MockAdapter` for unit tests

Never require a live SQL Server in unit tests.  The `MockAdapter` accepts a
callback that returns fixture data:

```dart
final mock = MockAdapter(
  onExecute: (sql, params) async => [
    {'id': 1, 'name': 'Alice', 'status': 'paid'},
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
```

### Capture SQL in tests

Use `SqlLogger.override()` to redirect debug logging into a test-accessible
buffer:

```dart
final logs = <String>[];
SqlLogger.override(logs.add);

await engine.query(
  select: ['orders.id'],
  from: 'orders',
  debugSql: true,
);

expect(logs, anyElement(contains('SELECT')));
```

### Test ambiguous paths explicitly

If your schema has paths with equal length, test that the engine resolves them
correctly via priority:

```dart
test('high-priority path is selected', () {
  final graph = JoinGraph()..build(testRelations);
  final resolver = JoinResolver(graph);
  final nodes = resolver.resolve(
    rootTable: 'orders',
    requiredTables: {'customers'},
    aliasManager: AliasManager(),
  );
  expect(nodes.first.tableName, 'customers'); // direct, not via invoices
});
```

### Reset cache stats between tests

```dart
setUp(() {
  engine.joinPathCache?.resetStats();
});

test('cache is warmed after first call', () async {
  await engine.query(select: ['orders.id'], from: 'orders');
  await engine.query(select: ['orders.id'], from: 'orders');
  expect(engine.joinPathCache?.hits, 1);
  expect(engine.joinPathCache?.misses, 1);
});
```

---

## Error Handling

### Handle `JoinResolutionError`

Thrown when the BFS cannot reach a required table.  Usually means a missing
relation declaration or a typo in a column reference.

```dart
try {
  final rows = await db.query(select: ['reports.summary'], from: 'orders');
} on JoinResolutionError catch (e) {
  // e.rootTable = 'orders', e.unreachableTable = 'reports'
  log.error('Missing relation: ${e.rootTable} → ${e.unreachableTable}');
}
```

### Handle `AmbiguousJoinPathError`

Thrown when multiple equal-priority shortest paths exist.  Fix by assigning
`priority` to the preferred relation:

```dart
try {
  final rows = await db.query(...);
} on AmbiguousJoinPathError catch (e) {
  // e.competingPaths lists all candidate JOIN chains
  log.error('Ambiguous: ${e.message}');
  log.error('Paths: ${e.competingPaths}');
  // Fix: add priority: 10 to the preferred Relation
}
```

### Handle `PoolExhaustedError`

Thrown when all pool connections are busy past `acquireTimeout`.  Options:

1. Increase `poolSize`.
2. Increase `acquireTimeout`.
3. Add a `RetryPolicy` to auto-retry:

```dart
EngineConfig(
  retryPolicy: RetryPolicy(
    maxAttempts: 3,
    retryOn: {PoolExhaustedError},
  ),
  ...
)
```

---

## Connection String

### Format reference

```
Server=hostname\instance,port;
Database=dbname;
User=username;
Password=secret;
Encrypt=True;
TrustServerCertificate=False;
Connection Timeout=15;
```

### Keep credentials out of source code

```dart
// ✅ Load from environment
final connectionString = Platform.environment['MSSQL_CONNECTION']!;

// ✅ Flutter Secure Storage
final storage = FlutterSecureStorage();
final connectionString = await storage.read(key: 'db_conn');

// ❌ Never hard-code
const connectionString = 'Server=prod.db;Password=SuperSecret'; // BAD
```

---

## Schema Registry Adoption

Enable schema validation for any endpoint that accepts column names from
external input:

```dart
// Define schema once
final schema = SchemaRegistry(
  tables: {
    'orders':     ['id', 'customer_id', 'status', 'total', 'order_date'],
    'customers':  ['id', 'name', 'email', 'city', 'region_id'],
    'products':   ['id', 'name', 'price', 'category_id'],
    'order_items':['id', 'order_id', 'product_id', 'qty', 'price'],
  },
);

// Pass at engine construction time
final db = MSSQLJoinEngine.create(
  connectionString: '...',
  relations: {...},
  schema: schema,
);
```

All queries using this engine will have identifiers validated against the
allow-list automatically.

---

*See also: [Security](security.md) · [Performance](performance.md) · [Getting Started](getting_started.md)*
