# Condition Builders

All `where` and `having` map values are converted to **parameterized SQL
fragments** by `ConditionBuilder`.  Values are **never** interpolated into the
SQL string — all user data flows through named parameters, preventing SQL
injection on values.

---

## Equality (default)

Any plain Dart value generates an equality condition:

```dart
where: {
  'orders.status': 'paid',    // [orders].[status] = @w_0
  'orders.customer_id': 42,   // [orders].[customer_id] = @w_1
}
```

Special conversions:

| Dart type | SQL value |
|-----------|-----------|
| `bool true` | `1` |
| `bool false` | `0` |
| `DateTime` | ISO 8601 string |
| `Duration` | total seconds (int) |

---

## IS NULL / IS NOT NULL

```dart
where: {
  'orders.deleted_at': null,     // [orders].[deleted_at] IS NULL
  'orders.shipped_at': notNull,  // [orders].[shipped_at] IS NOT NULL
}
```

---

## BETWEEN

```dart
where: {
  'orders.order_date': between(
    DateTime(2026, 4, 1),
    DateTime(2026, 4, 30),
  ),
}
// → [orders].[order_date] BETWEEN @w_0_start AND @w_0_end
```

Works with any comparable type: `int`, `double`, `DateTime`.

---

## LIKE / NOT LIKE

```dart
where: {
  'customers.email': like('%@gmail.com'),       // LIKE @w_0
  'customers.name':  notLike('%test%'),          // NOT LIKE @w_0
}
```

Standard SQL wildcards apply:
- `%` — any sequence of characters
- `_` — exactly one character

---

## Comparison Operators

```dart
where: {
  'orders.total': gt(500),     // > @w_0
  'orders.total': lt(9999),    // < @w_0
  'orders.total': gte(100),    // >= @w_0
  'orders.total': lte(1000),   // <= @w_0
  'orders.status': neq('cancelled'),  // <> @w_0
}
```

---

## IN (List Values)

Pass a `List` to generate an `IN (…)` clause:

```dart
where: {
  'orders.status': ['paid', 'shipped', 'delivered'],
}
// → [orders].[status] IN (@w_0_in0, @w_0_in1, @w_0_in2)
```

An **empty list** generates `1=0` (always false — consistent SQL semantics):

```dart
where: {
  'orders.status': <String>[],  // → 1=0 /* empty IN list */
}
```

---

## Multiple Conditions

All conditions in the map are combined with `AND`:

```dart
where: {
  'orders.status': 'paid',
  'orders.total': gt(100),
  'customers.city': 'Riyadh',
}
// → [orders].[status] = @w_0
//   AND [orders].[total] > @w_1
//   AND [customers].[city] = @w_2
```

---

## Column Qualification

Column keys are bracket-quoted automatically:

| Key format | SQL |
|------------|-----|
| `'table.column'` | `[table].[column]` |
| `'column'` (bare) | `[column]` |
| Aggregate expression (contains `(`) | passed through verbatim |

---

## HAVING Clause

The same condition factories work in `having`:

```dart
having: {
  sum('order_items.amount').havingRef: gt(1000),
  // → SUM([order_items].[amount]) > @h_0
}
```

Use `.havingRef` (not `.sql`) for the map key to omit the `AS [alias]` part.

---

## Custom Parameter Prefix

`ConditionBuilder.build` accepts a `paramPrefix` parameter:

```dart
final (clause, params) = ConditionBuilder.build(
  conditions: {'orders.id': 1},
  paramPrefix: 'filter',
);
// → [orders].[id] = @filter_0
```

---

## All Condition Factories

| Factory | SQL fragment |
|---------|-------------|
| `gt(value)` | `col > @p` |
| `lt(value)` | `col < @p` |
| `gte(value)` | `col >= @p` |
| `lte(value)` | `col <= @p` |
| `neq(value)` | `col <> @p` |
| `like(pattern)` | `col LIKE @p` |
| `notLike(pattern)` | `col NOT LIKE @p` |
| `between(start, end)` | `col BETWEEN @p_start AND @p_end` |
| `notNull` | `col IS NOT NULL` |
| `null` (literal) | `col IS NULL` |
| `List<T>` | `col IN (@p_in0, @p_in1, …)` |
| Any primitive | `col = @p` |

---

## Error Handling

Unsupported value types throw `QueryBuildError`:

```dart
try {
  await db.query(
    select: ['orders.id'],
    from: 'orders',
    where: {'orders.data': MyCustomObject()},  // not supported
  );
} on QueryBuildError catch (e) {
  print(e.message);
  print(e.field);   // 'orders.data'
}
```
