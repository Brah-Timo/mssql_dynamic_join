# Security

`mssql_dynamic_join` is designed with SQL injection prevention as a
first-class concern.  This document describes the threat model, the defence
layers, and how to use the security APIs correctly.

---

## Threat Model

A web or mobile application that builds SQL from user input faces two
injection surfaces:

| Surface | Example attack | Defence |
|---------|---------------|---------|
| **Value injection** | `' OR '1'='1` in a WHERE value | Parameterized queries |
| **Identifier injection** | `orders].[id]; DROP TABLE orders--` in a column name | Identifier validation + bracket quoting |

Standard parameterized queries protect against value injection but do **not**
protect against identifier injection.  `mssql_dynamic_join` addresses both.

---

## Layer 1 — Parameterized Values

Every value you pass in `where`, `having`, or `between` is bound as a named
SQL parameter.  Values are **never** interpolated into the SQL string.

### Example

```dart
// What you write
await db.query(
  select: ['orders.id', 'customers.name'],
  from: 'orders',
  where: {
    'orders.status': 'paid',
    'orders.total': gt(1000),
    'orders.date': between(DateTime(2026,1,1), DateTime(2026,12,31)),
  },
);
```

```sql
-- What the engine generates
SELECT [orders].[id], [customers].[name]
FROM [orders]
INNER JOIN [customers] AS [customers]
    ON [orders].[customer_id] = [customers].[id]
WHERE [orders].[status] = @w_0
  AND [orders].[total] > @w_1
  AND [orders].[date] BETWEEN @w_2 AND @w_3

-- Bound parameters (passed separately to the driver)
@w_0 = 'paid'
@w_1 = 1000
@w_2 = '2026-01-01T00:00:00.000'
@w_3 = '2026-12-31T00:00:00.000'
```

No user-supplied value touches the SQL string.

### Empty `IN` list safety

An empty `List` value generates `1=0` (matches nothing) rather than invalid
SQL or a full-table scan:

```dart
where: {'orders.status': []}  // → WHERE 1=0
```

---

## Layer 2 — Bracket-Quoted Identifiers

Every table name, column name, and alias produced by `SqlBuilder` is wrapped
in SQL Server bracket notation `[name]`.

This neutralizes any attempt to inject SQL through an identifier — even if an
attacker somehow controlled the column name string, brackets prevent escaping
the identifier context.

```sql
-- Safe regardless of what [identifier] contains
SELECT [user-controlled-column].[value]
```

The only characters that require special handling inside brackets are `]` itself
(which is doubled: `]]`).  `IdentifierValidator` rejects any identifier that
contains `]` entirely, making this edge case unreachable.

---

## Layer 3 — `IdentifierValidator`

All identifiers used in dynamic query building are passed through
`IdentifierValidator` which applies two checks:

### Check 1: Safe character pattern

```
^[a-zA-Z_][a-zA-Z0-9_$#@]*$
```

This matches every legal SQL Server identifier character and rejects anything
outside it, including SQL injection strings like:

```
orders; DROP TABLE orders--
orders' OR '1'='1
orders].[id]; EXEC xp_cmdshell
```

### Check 2: Allow-list validation (optional but recommended)

When a `SchemaRegistry` is provided, `IdentifierValidator` additionally checks
that the identifier appears in the registered schema.  Unknown identifiers
throw `QueryBuildError` before any SQL is generated.

```dart
// Any query referencing an unregistered column throws immediately
await db.query(
  select: ['orders.unknown_column'],  // → QueryBuildError at build time
  from: 'orders',
);
```

### Standalone usage

```dart
import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';

final knownTables = {'orders', 'customers', 'products'};

// Validate only
IdentifierValidator.validate('orders', knownTables);   // OK
IdentifierValidator.validate('unknown', knownTables);  // throws QueryBuildError

// Escape only (no validation)
IdentifierValidator.escape('orders');   // → '[orders]'

// Validate + escape in one step
final safe = IdentifierValidator.validateAndEscape('orders.id', knownTables);

// Non-throwing check
if (!IdentifierValidator.isValid('orders')) {
  // handle
}
```

---

## Layer 4 — `SchemaRegistry` Allow-List

`SchemaRegistry` provides a compile-time column allow-list.  Every query
referencing a table or column not in the registry is rejected before SQL
generation even begins.

```dart
final schema = SchemaRegistry(
  tables: {
    'orders': ['id', 'customer_id', 'status', 'order_date', 'total'],
    'customers': ['id', 'name', 'email', 'city'],
  },
);

final db = MSSQLJoinEngine.create(
  connectionString: '...',
  relations: {...},
  schema: schema,
);

// These throw QueryBuildError immediately:
await db.query(select: ['orders.secret_field'],       from: 'orders');  // ✗
await db.query(select: ['orders.id'],                 from: 'unknown'); // ✗
await db.query(select: ['orders.id'; 'DROP TABLE--'], from: 'orders');  // ✗
```

### When to use SchemaRegistry

Use it when any part of the `select`, `where`, `groupBy`, `orderBy`, or
`having` keys comes from outside the application code — for example, from:

- User-supplied filter parameters in a REST API.
- Dynamic report column selection from a UI form.
- A query builder front-end that passes column names.

---

## Layer 5 — Type Safety at the Dart Level

Because `QueryOptions` is a typed Dart record, column names must be strings
and values must be `dynamic`.  Untrusted values that arrive as integers, lists,
or typed condition objects are handled by `TypeConverter` and
`ConditionBuilder` before binding — eliminating type-confusion injection paths.

---

## Injection Prevention Summary

| Attack vector | Protected by | Verified by |
|---------------|-------------|-------------|
| Malicious WHERE value | Parameterized binding (`@w_N`) | Test: `condition_builder_test.dart` |
| Malicious column name in `select` | `IdentifierValidator` + `SchemaRegistry` | Test: `identifier_validator_test.dart` |
| Malicious table name in `from` | `IdentifierValidator` + `SchemaRegistry` | Test: `schema_registry_test.dart` |
| Malicious `orderBy` / `groupBy` | `IdentifierValidator` at SQL build time | Test: `sql_builder_test.dart` |
| Empty IN list | Generates `1=0` | Test: `condition_builder_test.dart` |
| `NULL` injection | Generates `IS NULL` clause | Test: `condition_builder_test.dart` |
| Identifier bracket escape (`]`) | Rejected by safe-character pattern | Test: `identifier_validator_test.dart` |
| `rawQuery()` | **No protection** — caller responsibility | N/A |

---

## `rawQuery()` — Security Responsibility

`rawQuery()` is an escape hatch for CTEs, stored procedures, and complex
subqueries.  It passes the SQL string and parameter map **directly** to the
driver adapter.  The engine performs no validation, no parameterization, and
no bracket-quoting on raw SQL.

**Rules for safe `rawQuery()` usage:**

1. **Never** interpolate user input into the SQL string.
2. **Always** use named parameters for user values:

```dart
// UNSAFE — do not do this
final sql = 'SELECT id FROM orders WHERE status = "${userInput}"';

// SAFE — parameterize manually
final rows = await db.rawQuery(
  'SELECT [id] FROM [orders] WHERE [status] = @status',
  {'@status': userInput},  // value bound via driver, never interpolated
);
```

3. Consider using `IdentifierValidator.validate()` on any identifier that
   comes from untrusted input before concatenating it into a raw SQL string.

---

## Connection String Security

Connection strings contain credentials.  Follow these guidelines:

- Store connection strings in environment variables or a secrets vault —
  never hard-code them.
- Use Flutter's `flutter_dotenv` or platform-specific secure storage.
- Restrict SQL Server login permissions to the minimum needed (SELECT only
  for read-only endpoints).
- Use TLS (`Encrypt=True;TrustServerCertificate=False`) in production.

```dart
// Good: load from environment
final db = MSSQLJoinEngine.create(
  connectionString: Platform.environment['DB_CONNECTION']!,
  relations: {...},
);
```

---

## Security Checklist

- [ ] No user input is passed directly to `select`, `from`, or `groupBy` without
      `IdentifierValidator.validate()` or `SchemaRegistry` enforcement.
- [ ] `SchemaRegistry` is configured with all tables and columns used in public-
      facing queries.
- [ ] `rawQuery()` calls never interpolate user input into the SQL string.
- [ ] Connection string is loaded from environment variables or a secrets vault.
- [ ] SQL Server login uses minimum-privilege permissions.
- [ ] TLS is enabled for the database connection in production.
- [ ] `RetryPolicy` is configured to avoid retrying security-exception types.

---

*See also: [Schema Registry](schema_registry.md) · [API Reference — IdentifierValidator](api_reference.md#identifiervalidator) · [Best Practices](best_practices.md)*
