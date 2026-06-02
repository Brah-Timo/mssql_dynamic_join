# Aggregate Function DSL

The aggregate DSL lets you build T-SQL aggregate expressions without writing
raw SQL strings.  All expressions use SQL Server bracket-quoted identifiers
and can be used directly in the `select` list or as `having` map keys.

---

## Basic Usage

```dart
import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';

final rows = await db.query(
  select: [
    'customers.city',
    sum('order_items.amount', as: 'revenue').sql,
    count('*').sql,
    avg('products.price', as: 'avg_price').sql,
  ],
  from: 'orders',
  groupBy: ['customers.city'],
  having: {
    sum('order_items.amount').havingRef: gt(1000),
  },
);
```

---

## Factory Functions

### `sum(expr, {as})`

```dart
sum('order_items.amount').sql
// → 'SUM([order_items].[amount])'

sum('order_items.amount', as: 'revenue').sql
// → 'SUM([order_items].[amount]) AS [revenue]'
```

### `avg(expr, {as})`

```dart
avg('products.price').sql
// → 'AVG([products].[price])'

avg('products.price', as: 'avg_price').sql
// → 'AVG([products].[price]) AS [avg_price]'
```

### `count(expr, {as})`

```dart
count('*').sql                        // → 'COUNT(*)'
count('orders.id').sql                // → 'COUNT([orders].[id])'
count('orders.id', as: 'total').sql   // → 'COUNT([orders].[id]) AS [total]'
```

### `min(expr, {as})` / `max(expr, {as})`

```dart
min('products.price').sql             // → 'MIN([products].[price])'
max('products.price', as: 'top').sql  // → 'MAX([products].[price]) AS [top]'
```

### `stdev(expr, {as})` / `variance(expr, {as})`

```dart
stdev('orders.total').sql     // → 'STDEV([orders].[total])'
variance('orders.total').sql  // → 'VAR([orders].[total])'
```

---

## Fluent Modifiers

### `.as(alias)` — add or change alias

```dart
sum('order_items.amount').as('total').sql
// → 'SUM([order_items].[amount]) AS [total]'
```

### `.distinct()` — add DISTINCT keyword

```dart
count('orders.customer_id').distinct().sql
// → 'COUNT(DISTINCT [orders].[customer_id])'

avg('products.price').distinct().as('distinct_avg').sql
// → 'AVG(DISTINCT [products].[price]) AS [distinct_avg]'
```

---

## SQL Properties

| Property | Description | Example |
|----------|-------------|---------|
| `.sql` | Full expression with optional `AS [alias]` | `SUM([x]) AS [y]` |
| `.havingRef` | Bare expression without alias | `SUM([x])` |
| `.resultKey` | Alias name if set, else `havingRef` | `y` or `SUM([x])` |

---

## HAVING with Aggregates

Use `.havingRef` as the map key (not `.sql`):

```dart
having: {
  sum('order_items.amount').havingRef: gt(5000),
  // → HAVING SUM([order_items].[amount]) > @h_0
}
```

Combining multiple HAVING conditions:

```dart
having: {
  sum('order_items.amount').havingRef: gt(1000),
  count('*').havingRef: gte(5),
  // → HAVING SUM([...]) > @h_0 AND COUNT(*) >= @h_1
}
```

---

## Identifier Qualification

The DSL automatically bracket-qualifies all column references:

| Input | Output |
|-------|--------|
| `'order_items.amount'` | `[order_items].[amount]` |
| `'amount'` (bare) | `[amount]` |
| `'*'` | `*` (unchanged) |
| Complex expression with `(` or ` ` | passed through verbatim |

---

## Complete Example

```dart
final rows = await db.query(
  select: [
    'customers.city',
    'products.name',
    sum('order_items.qty', as: 'total_qty').sql,
    sum('order_items.amount', as: 'revenue').sql,
    avg('products.price', as: 'avg_price').sql,
    count('orders.id', as: 'order_count').sql,
  ],
  from: 'orders',
  where: {
    'orders.order_date': between(DateTime(2026, 1, 1), DateTime(2026, 12, 31)),
  },
  groupBy: ['customers.city', 'products.name'],
  having: {
    sum('order_items.amount').havingRef: gt(10000),
    count('orders.id').havingRef: gte(10),
  },
  orderBy: ['revenue DESC'],
  limit: 50,
);
```

Generated SQL:

```sql
SELECT TOP 50
       [customers].[city],
       [products].[name],
       SUM([order_items].[qty]) AS [total_qty],
       SUM([order_items].[amount]) AS [revenue],
       AVG([products].[price]) AS [avg_price],
       COUNT([orders].[id]) AS [order_count]
FROM [orders]
INNER JOIN [customers] AS [customers]
    ON [orders].[customer_id] = [customers].[id]
INNER JOIN [order_items] AS [order_items]
    ON [orders].[order_id] = [order_items].[order_id]
INNER JOIN [products] AS [products]
    ON [order_items].[product_id] = [products].[id]
WHERE [orders].[order_date] BETWEEN @w_0_start AND @w_0_end
GROUP BY [customers].[city], [products].[name]
HAVING SUM([order_items].[amount]) > @h_0
   AND COUNT([orders].[id]) >= @h_1
ORDER BY [revenue] DESC
```
