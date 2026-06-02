// ignore_for_file: avoid_print

/// # mssql_dynamic_join — Comprehensive Usage Example
///
/// This file demonstrates every major feature of the package.
///
/// **Note**: The examples below are designed to be self-documenting.
/// Replace the connection string, table names, and column names with
/// your actual database schema.
///
/// Since `mssql_connection` is a peer dependency that requires a real
/// SQL Server, this example uses a `MockAdapter` when no live server
/// is available.  In your Flutter app, replace `MockAdapter` with
/// `MssqlConnectionAdapter()` or your own subclass.
library;

import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';

import '../test/helpers/mock_adapter.dart';

// ─── Fake data ────────────────────────────────────────────────────────────────

final _fakeRows = [
  {'city': 'Riyadh', 'product': 'Laptop', 'revenue': 45000.0},
  {'city': 'Jeddah', 'product': 'Phone', 'revenue': 28000.0},
  {'city': 'Riyadh', 'product': 'Tablet', 'revenue': 15000.0},
];

// ─── Engine setup ─────────────────────────────────────────────────────────────

/// Creates the engine with a mock adapter so the example runs offline.
///
/// In production, omit [adapterFactory] to use the default
/// [MssqlConnectionAdapter], or pass your own implementation.
Future<MSSQLJoinEngine> _createEngine() async {
  final mock = MockAdapter(onExecute: (_, __) async => _fakeRows);

  final engine = MSSQLJoinEngine.create(
    connectionString: 'Server=192.168.1.100;Database=SalesDB;'
        'User=sa;Password=P@ssw0rd!',
    relations: {
      // Declare every table relation ONCE here.
      // The engine will figure out all JOIN paths automatically.
      'orders': {
        // orders.customer_id → customers.id
        'customer': Relation('customers', 'customer_id', 'id'),
        // orders.order_id → order_items.order_id
        'items': Relation('order_items', 'order_id', 'order_id'),
      },
      'order_items': {
        // order_items.product_id → products.id
        'product': Relation('products', 'product_id', 'id'),
      },
      'products': {
        // products.category_id → categories.id
        'category': Relation('categories', 'category_id', 'id'),
      },
      'customers': {
        // customers.region_id → regions.id  (LEFT JOIN)
        'region': Relation(
          'regions',
          'region_id',
          'id',
          joinType: JoinType.left,
        ),
      },
    },
    adapterFactory: () => mock,
  );

  await engine.initialize();
  return engine;
}

// ─── Example 1: Revenue by city + product ─────────────────────────────────────

Future<void> example1SalesByCity(MSSQLJoinEngine db) async {
  print('\n══════════════════════════════════════════');
  print(' Example 1: Revenue by city and product');
  print('══════════════════════════════════════════');

  // The engine auto-detects that customers, order_items, and products
  // must be JOINed to answer this query.
  final rows = await db.query(
    select: [
      'customers.city',
      'products.name',
      'SUM(order_items.qty * order_items.price) as revenue',
    ],
    from: 'orders',
    where: {
      'orders.order_date': between(
        DateTime(2026, 4, 1),
        DateTime(2026, 4, 30),
      ),
      'orders.status': 'paid',
    },
    groupBy: ['customers.city', 'products.name'],
    orderBy: ['revenue DESC'],
    limit: 10,
    debugSql: true, // prints generated SQL to console
  );

  print('\n📊 Results:');
  for (final row in rows) {
    print('  ${row['city']} | ${row['product']} | ${row['revenue']}');
  }
}

// ─── Example 2: Single record lookup ─────────────────────────────────────────

Future<void> example2FirstRecord(MSSQLJoinEngine db) async {
  print('\n══════════════════════════════════════════');
  print(' Example 2: First order from Riyadh');
  print('══════════════════════════════════════════');

  final order = await db.first(
    select: ['orders.id', 'orders.total', 'customers.name'],
    from: 'orders',
    where: {
      'customers.city': 'Riyadh',
      'orders.status': neq('cancelled'),
    },
    orderBy: ['orders.order_date DESC'],
  );

  if (order != null) {
    print('  Order ID   : ${order['id']}');
    print('  Customer   : ${order['name']}');
    print('  Total      : ${order['total']}');
  } else {
    print('  No matching order found.');
  }
}

// ─── Example 3: Count ─────────────────────────────────────────────────────────

Future<void> example3Count(MSSQLJoinEngine db) async {
  print('\n══════════════════════════════════════════');
  print(' Example 3: Count pending orders > 500');
  print('══════════════════════════════════════════');

  final total = await db.count(
    from: 'orders',
    where: {
      'orders.status': 'pending',
      'orders.total': gt(500.0),
    },
  );

  print('  Total pending high-value orders: $total');
}

// ─── Example 4: Exists check ──────────────────────────────────────────────────

Future<void> example4Exists(MSSQLJoinEngine db) async {
  print('\n══════════════════════════════════════════');
  print(' Example 4: Exists check');
  print('══════════════════════════════════════════');

  final hasVipCustomers = await db.exists(
    from: 'customers',
    where: {'customers.type': 'VIP'},
  );

  print('  VIP customers exist: $hasVipCustomers');
}

// ─── Example 5: Pagination ────────────────────────────────────────────────────

Future<void> example5Pagination(MSSQLJoinEngine db) async {
  print('\n══════════════════════════════════════════');
  print(' Example 5: Paginated orders (page 2)');
  print('══════════════════════════════════════════');

  final page = await db.paginate(
    select: ['orders.id', 'orders.total', 'customers.name'],
    from: 'orders',
    orderBy: ['orders.id ASC'],
    page: 2,
    pageSize: 10,
    where: {'orders.status': 'paid'},
  );

  print('  Page 2 rows returned: ${page.length}');
}

// ─── Example 6: LIKE / IN / BETWEEN ──────────────────────────────────────────

Future<void> example6AdvancedConditions(MSSQLJoinEngine db) async {
  print('\n══════════════════════════════════════════');
  print(' Example 6: Advanced conditions');
  print('══════════════════════════════════════════');

  final rows = await db.query(
    select: ['orders.id', 'customers.name', 'customers.email'],
    from: 'orders',
    where: {
      // LIKE: email ends with @company.com
      'customers.email': like('%@company.com'),
      // IN: only these statuses
      'orders.status': ['paid', 'shipped'],
      // BETWEEN: order total range
      'orders.total': between(100.0, 5000.0),
      // IS NOT NULL: must have a shipped_at timestamp
      'orders.shipped_at': notNull,
    },
  );

  print('  Matched rows: ${rows.length}');
}

// ─── Example 7: LEFT JOIN via JoinType.left ────────────────────────────────────

Future<void> example7LeftJoin(MSSQLJoinEngine db) async {
  print('\n══════════════════════════════════════════');
  print(' Example 7: Customers with optional region');
  print('══════════════════════════════════════════');

  // The customers → regions relation was declared with JoinType.left,
  // so even customers without a region are included.
  final rows = await db.query(
    select: ['customers.name', 'regions.name'],
    from: 'customers',
    limit: 5,
  );

  print('  Customers returned: ${rows.length}');
}

// ─── Example 8: SQL preview ───────────────────────────────────────────────────

void example8PreviewSql(MSSQLJoinEngine db) {
  print('\n══════════════════════════════════════════');
  print(' Example 8: SQL preview (no DB call)');
  print('══════════════════════════════════════════');

  final sql = db.previewSql(
    select: [
      'customers.city',
      'COUNT(*) as order_count',
    ],
    from: 'orders',
    where: {'orders.status': 'paid'},
    groupBy: ['customers.city'],
    having: {'order_count': gt(5)},
    orderBy: ['order_count DESC'],
    limit: 10,
  );

  print('\n$sql');
}

// ─── Example 9: Raw SQL escape hatch ──────────────────────────────────────────

Future<void> example9RawQuery(MSSQLJoinEngine db) async {
  print('\n══════════════════════════════════════════');
  print(' Example 9: Raw SQL escape hatch');
  print('══════════════════════════════════════════');

  final rows = await db.rawQuery(
    '''
    WITH RankedOrders AS (
      SELECT
        o.id,
        o.customer_id,
        o.total,
        ROW_NUMBER() OVER (
          PARTITION BY o.customer_id
          ORDER BY o.total DESC
        ) AS rn
      FROM orders o
      WHERE o.status = @status
    )
    SELECT id, customer_id, total
    FROM RankedOrders
    WHERE rn = 1
    ''',
    {'@status': 'paid'},
  );

  print('  Top-order-per-customer rows: ${rows.length}');
}

// ─── Example 10: QueryResult with metadata ────────────────────────────────────

Future<void> example10QueryResult(MSSQLJoinEngine db) async {
  print('\n══════════════════════════════════════════');
  print(' Example 10: Rich QueryResult');
  print('══════════════════════════════════════════');

  final result = await db.queryResult(
    select: ['orders.id', 'customers.name'],
    from: 'orders',
    limit: 5,
  );

  print('  Rows returned  : ${result.rowCount}');
  print('  Execution time : ${result.executionTime.inMilliseconds} ms');
  print('  SQL executed   :');
  for (final line in result.executedSql.split('\n')) {
    print('    $line');
  }
}

// ─── Main ─────────────────────────────────────────────────────────────────────

Future<void> main() async {
  print('\n┌──────────────────────────────────────────┐');
  print('│  mssql_dynamic_join — Full Feature Demo  │');
  print('└──────────────────────────────────────────┘');

  final db = await _createEngine();

  await example1SalesByCity(db);
  await example2FirstRecord(db);
  await example3Count(db);
  await example4Exists(db);
  await example5Pagination(db);
  await example6AdvancedConditions(db);
  await example7LeftJoin(db);
  example8PreviewSql(db);
  await example9RawQuery(db);
  await example10QueryResult(db);

  await db.dispose();

  print('\n✅  All examples completed successfully.');
}
