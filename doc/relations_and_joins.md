# Relations and Joins

## Defining Relations

Relations describe how tables are linked by foreign keys.  A relation is always
declared from the perspective of the **source** table:

```dart
'orders': {
  // logical alias    target table    FK column      PK column
  'customer':    Relation('customers',   'customer_id', 'id'),
  'items':       Relation('order_items', 'order_id',    'order_id'),
},
'order_items': {
  'product':     Relation('products',    'product_id',  'id'),
},
'products': {
  'category':    Relation('categories',  'category_id', 'id'),
},
```

The engine builds a directed graph from these declarations and uses **BFS** to
discover the shortest JOIN path between any two tables at query time.

---

## JOIN Types

The default JOIN type is `INNER JOIN`.  Override it per relation:

```dart
Relation(
  'customers',
  'customer_id',
  'id',
  joinType: JoinType.left,        // LEFT JOIN
)
```

Available types:

| `JoinType` | SQL |
|------------|-----|
| `JoinType.inner` (default) | `INNER JOIN` |
| `JoinType.left` | `LEFT JOIN` |
| `JoinType.right` | `RIGHT JOIN` |
| `JoinType.fullOuter` | `FULL OUTER JOIN` |

---

## Bidirectional Relation Resolution

### Problem

Without bidirectional resolution, you must declare symmetric relations to
query in both directions:

```dart
// Forward
'orders': {'customer': Relation('customers', 'customer_id', 'id')}
// Reverse (required without bidirectionality)
'customers': {'orders': Relation('orders', 'id', 'customer_id')}
```

### Solution

Set `autoReverseRelations: true` in `EngineConfig` (it is **enabled by default**):

```dart
EngineConfig(
  connectionString: '...',
  relations: {
    // Only declare ONE direction
    'orders': {'customer': Relation('customers', 'customer_id', 'id')},
  },
  autoReverseRelations: true,   // ← automatically adds customers → orders
)
```

Now the engine resolves paths in **both directions**:

```
orders → customers   ✅ (declared)
customers → orders   ✅ (auto-generated)
```

Multi-hop reverse paths also work automatically:

```
products → order_items → orders → customers   ✅
```

### Disabling Auto-Reverse

```dart
EngineConfig(
  autoReverseRelations: false,  // strict directed graph
  ...
)
```

---

## Ambiguous Path Detection

### Problem

When multiple shortest paths of equal length connect the root to a required
table, the engine cannot choose automatically and throws `AmbiguousJoinPathError`:

```
orders → customers → invoices
orders → invoices               ← shorter? no, same length via different route
```

### Solution: Relation Priority

Assign a **higher `priority`** to the preferred path.  The resolver picks the
path whose minimum relation priority is highest:

```dart
'orders': {
  // Preferred — higher priority
  'customer_direct': Relation(
    'customers', 'customer_id', 'id',
    priority: 10,
  ),
  // Alternative (will only be used when above is not available)
  'customer_via_invoice': Relation(
    'invoices', 'invoice_id', 'id',
    priority: 0,
  ),
}
```

If two paths still tie on priority, `AmbiguousJoinPathError` is thrown with
a `competingPaths` list for inspection:

```dart
try {
  final rows = await db.query(select: [...], from: 'orders');
} on AmbiguousJoinPathError catch (e) {
  print('Competing paths:');
  for (final path in e.competingPaths) {
    print('  $path');
  }
}
```

---

## BFS Algorithm Details

The resolver uses iterative BFS (not recursive) for memory efficiency:

1. **Seed** the queue with all direct neighbours of the root table.
2. **Dequeue** each entry; skip already-visited tables.
3. For each candidate table, check:
   - Is it in `requiredTables`? → include as a JOIN node.
   - Does a DFS from it lead to any required table? → include as a **bridge node**.
4. For included nodes, register an alias and enqueue their neighbours.
5. After BFS completes, verify all required tables were reached; otherwise throw
   `JoinResolutionError`.

### Bridge Nodes

A bridge node is a table that is **not** itself required but must be included
because it lies on the only path to a required table:

```
orders → order_items → products    (products is required)
                ↑
         bridge node
```

`order_items` is automatically included even though it wasn't in `select`.

---

## Self-Joins

The `AliasManager` supports self-joins by generating unique aliases:

```
employees        →  alias: employees        (first occurrence)
employees again  →  alias: employees_2     (second occurrence)
```

Declare the self-join explicitly:

```dart
'employees': {
  'manager': Relation(
    'employees',   // same table
    'manager_id',  // FK in child row
    'id',          // PK of manager row
  ),
}
```

---

## Path Caching

Resolved JOIN paths are cached in an **LRU cache** keyed by
`rootTable|sorted(requiredTables)`.  Configure the cache size:

```dart
EngineConfig(
  joinPathCacheSize: 2000,   // default: 1000; 0 = disabled
  ...
)
```

Inspect cache statistics:

```dart
final cache = db.joinPathCache;
print('Hits:   ${cache.hits}');
print('Misses: ${cache.misses}');
print('Ratio:  ${(cache.hitRatio * 100).toStringAsFixed(1)}%');
```

Manually invalidate after schema changes:

```dart
db.joinPathCache.invalidate('orders');   // remove all entries mentioning 'orders'
db.joinPathCache.clear();                // wipe everything
```

---

## Generated SQL Example

Given:

```dart
select: ['customers.city', 'products.name', 'COUNT(*) AS cnt'],
from: 'orders',
groupBy: ['customers.city', 'products.name'],
```

Generated T-SQL:

```sql
SELECT [customers].[city],
       [products].[name],
       COUNT(*) AS cnt
FROM [orders]
INNER JOIN [customers] AS [customers]
    ON [orders].[customer_id] = [customers].[id]
INNER JOIN [order_items] AS [order_items]
    ON [orders].[order_id] = [order_items].[order_id]
INNER JOIN [products] AS [products]
    ON [order_items].[product_id] = [products].[id]
GROUP BY [customers].[city], [products].[name]
```

All identifiers are bracket-quoted.  All values are named parameters.
