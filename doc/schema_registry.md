# Schema Registry

`SchemaRegistry` is an **optional** companion to `MSSQLJoinEngine` that records
your database schema (table names and column names) in memory.

## Why use it?

| Benefit | Details |
|---------|---------|
| **Identifier validation** | Reject queries that reference unknown tables or columns before they reach SQL Server |
| **SQL injection via identifiers** | Parameterized queries protect values, but identifier-injection still possible without validation |
| **IDE auto-completion support** | Expose `columnsForTable` and `tablesForColumn` to tooling |
| **Safety gate** | Prevent typos (`'oders.id'`) from generating silently-wrong queries |

---

## Setup

```dart
final schema = SchemaRegistry(
  tables: {
    'orders':      ['id', 'customer_id', 'status', 'total', 'order_date'],
    'customers':   ['id', 'name', 'email', 'city', 'country'],
    'order_items': ['id', 'order_id', 'product_id', 'qty', 'price'],
    'products':    ['id', 'name', 'category_id', 'price'],
    'categories':  ['id', 'name', 'parent_id'],
  },
);
```

---

## Validation Methods

### `validateTable(tableName)`

```dart
schema.validateTable('orders');     // ✅ OK
schema.validateTable('invoices');   // ❌ throws QueryBuildError
```

### `validateColumn(tableName, columnName)`

```dart
schema.validateColumn('orders', 'status');     // ✅ OK
schema.validateColumn('orders', 'unknown');    // ❌ throws QueryBuildError
schema.validateColumn('invoices', 'id');       // ❌ throws QueryBuildError (unknown table)
```

### `validateRef(ref)` — combined table.column ref

```dart
schema.validateRef('orders.status');   // ✅ OK
schema.validateRef('orders.*');        // ✅ OK (wildcard)
schema.validateRef('status');          // ✅ OK if 'status' exists in any table
schema.validateRef('nonexistent');     // ❌ throws QueryBuildError
```

---

## Lookup Methods

### `columnsForTable(tableName)`

```dart
final cols = schema.columnsForTable('orders');
// → ['id', 'customer_id', 'status', 'total', 'order_date']
```

Returns an empty list when the table is not registered.

### `tablesForColumn(columnName)`

```dart
final tables = schema.tablesForColumn('id');
// → {'orders', 'customers', 'order_items', 'products', 'categories'}
```

Useful for IDE auto-completion: find all tables that have a given column.

### `hasTable(tableName)` / `hasColumn(tableName, columnName)`

```dart
schema.hasTable('orders')               // → true
schema.hasTable('invoices')             // → false
schema.hasColumn('orders', 'status')    // → true
schema.hasColumn('orders', 'unknown')   // → false
```

---

## Statistics

```dart
print(schema.tableCount);    // → 5
print(schema.columnCount);   // → unique column names across all tables
print(schema.tableNames);    // → {'orders', 'customers', ...}
print(schema.allColumns);    // → {'id', 'customer_id', 'status', ...}
print(schema.toString());
// → SchemaRegistry(5 tables, 14 unique columns)
```

---

## Integrating with IdentifierValidator

```dart
// Validate a query column reference against the schema
IdentifierValidator.validateColumnRef(
  'orders.status',
  allowedTables: schema.tableNames,
);
```

---

## Pre-Query Validation Hook

Wrap your engine calls with schema validation:

```dart
void validateQueryRefs(
  SchemaRegistry schema,
  List<String> select,
  Map<String, dynamic>? where,
) {
  for (final ref in select) {
    if (!ref.contains('(') && ref != '*') {
      schema.validateRef(ref.split(' ').first);
    }
  }
  for (final key in where?.keys ?? <String>[]) {
    schema.validateRef(key);
  }
}

// Usage
validateQueryRefs(schema, select: select, where: where);
final rows = await db.query(select: select, from: 'orders', where: where);
```

---

## Error Messages

`QueryBuildError` includes the field name for easy debugging:

```dart
try {
  schema.validateColumn('orders', 'non_existent');
} on QueryBuildError catch (e) {
  print(e.message);
  // Unknown column "non_existent" on table "orders".
  // Known columns: id, customer_id, status, total, order_date.
  print(e.field);   // 'orders.non_existent'
}
```

---

## Identifier Validator (standalone)

For cases where you don't need a full schema registry, use `IdentifierValidator`
directly:

```dart
// Validate a single identifier (no allow-list check)
IdentifierValidator.validate('order_items');  // ✅
IdentifierValidator.validate('');             // ❌ throws QueryBuildError
IdentifierValidator.validate('my table');     // ❌ spaces not allowed
IdentifierValidator.validate('1orders');      // ❌ must start with letter or _

// Escape for safe SQL inclusion
IdentifierValidator.escape('orders');           // → '[orders]'
IdentifierValidator.escape('orders.order_id'); // → '[orders].[order_id]'

// Validate + escape
IdentifierValidator.validateAndEscape('orders'); // → '[orders]'

// Quick safety check (returns bool, does not throw)
IdentifierValidator.isSafe('orders');    // → true
IdentifierValidator.isSafe('bad id');    // → false
```

### Safe Character Pattern

```
[a-zA-Z_][a-zA-Z0-9_$#@]*
```

Covers all legal SQL Server regular identifier characters.
