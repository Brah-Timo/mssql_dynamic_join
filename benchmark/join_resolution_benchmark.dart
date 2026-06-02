// ignore_for_file: avoid_print

/// # Join Resolution Benchmark
///
/// Measures the overhead of:
/// 1. BFS graph traversal (JoinResolver)
/// 2. SQL generation (SqlBuilder)
/// 3. Full previewSql() pipeline (no DB round-trip)
///
/// Run with:
/// ```
/// dart run benchmark/join_resolution_benchmark.dart
/// ```
library;

import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';

// ─── Schema fixture ───────────────────────────────────────────────────────────

final _relations = {
  'orders': {
    'customer': Relation('customers', 'customer_id', 'id'),
    'items': Relation('order_items', 'order_id', 'order_id'),
    'invoice': Relation('invoices', 'order_id', 'order_id'),
  },
  'order_items': {
    'product': Relation('products', 'product_id', 'id'),
  },
  'products': {
    'category': Relation('categories', 'category_id', 'id'),
    'supplier': Relation('suppliers', 'supplier_id', 'id'),
  },
  'suppliers': {
    'country': Relation('countries', 'country_id', 'id'),
  },
  'customers': {
    'region': Relation('regions', 'region_id', 'id', joinType: JoinType.left),
    'segment': Relation('segments', 'segment_id', 'id'),
  },
  'invoices': {
    'payment': Relation('payments', 'invoice_id', 'id'),
  },
};

// ─── Benchmark helpers ────────────────────────────────────────────────────────

String _pad(String s, int width) =>
    s.padLeft(width);

void _printRow(String label, int iterations, Duration elapsed) {
  final perMs = elapsed.inMicroseconds / iterations;
  print(
    '  ${label.padRight(40)} '
    '${_pad(iterations.toString(), 8)} iterations  '
    '${_pad(elapsed.inMilliseconds.toString(), 6)} ms total  '
    '${perMs.toStringAsFixed(2).padLeft(8)} µs/iter',
  );
}

// ─── Benchmarks ───────────────────────────────────────────────────────────────

void benchmarkSingleHopPreview(MSSQLJoinEngine db, int n) {
  final sw = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    db.previewSql(
      select: ['orders.id', 'customers.name'],
      from: 'orders',
    );
  }
  sw.stop();
  _printRow('Single-hop JOIN (orders→customers)', n, sw.elapsed);
}

void benchmarkThreeHopPreview(MSSQLJoinEngine db, int n) {
  final sw = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    db.previewSql(
      select: [
        'orders.id',
        'customers.city',
        'products.name',
        'categories.label',
      ],
      from: 'orders',
    );
  }
  sw.stop();
  _printRow('Three-hop JOIN (orders→items→products→categories)', n, sw.elapsed);
}

void benchmarkFiveHopPreview(MSSQLJoinEngine db, int n) {
  final sw = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    db.previewSql(
      select: [
        'orders.id',
        'customers.city',
        'products.name',
        'categories.label',
        'suppliers.name',
        'countries.name',
      ],
      from: 'orders',
    );
  }
  sw.stop();
  _printRow('Five-hop JOIN (orders→...→countries)', n, sw.elapsed);
}

void benchmarkWithComplexWhere(MSSQLJoinEngine db, int n) {
  final sw = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    db.previewSql(
      select: [
        'customers.city',
        'products.name',
        'SUM(order_items.qty * order_items.price) as revenue',
      ],
      from: 'orders',
      where: {
        'orders.order_date': between(
          DateTime(2026, 1, 1),
          DateTime(2026, 12, 31),
        ),
        'orders.status': ['paid', 'shipped'],
        'customers.city': like('%Riyadh%'),
        'products.price': gt(100),
        'orders.deleted_at': null,
      },
      groupBy: ['customers.city', 'products.name'],
      having: {'revenue': gte(1000.0)},
      orderBy: ['revenue DESC'],
      limit: 25,
      offset: 50,
    );
  }
  sw.stop();
  _printRow('Complex query (5 where + group + having + pagination)', n, sw.elapsed);
}

void benchmarkGraphBuild(int n) {
  final sw = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    final _ = MSSQLJoinEngine.create(
      connectionString:
          'Server=127.0.0.1;Database=DB;User=sa;Password=Test!',
      relations: _relations,
    );
  }
  sw.stop();
  _printRow('Engine construction (graph build only)', n, sw.elapsed);
}

// ─── Main ─────────────────────────────────────────────────────────────────────

Future<void> main() async {
  print('\n┌──────────────────────────────────────────────────────────┐');
  print('│  mssql_dynamic_join — Join Resolution Benchmark          │');
  print('└──────────────────────────────────────────────────────────┘\n');

  // Build engine once for query benchmarks
  final db = MSSQLJoinEngine.create(
    connectionString: 'Server=127.0.0.1;Database=DB;User=sa;Password=Test!',
    relations: _relations,
  );

  const iterations = 10000;

  print('  Iterations per benchmark: $iterations\n');

  print('  ${'-' * 80}');
  benchmarkSingleHopPreview(db, iterations);
  benchmarkThreeHopPreview(db, iterations);
  benchmarkFiveHopPreview(db, iterations);
  benchmarkWithComplexWhere(db, iterations);
  benchmarkGraphBuild(1000);
  print('  ${'-' * 80}');

  print('\n  ✅  Benchmark complete.\n');
  print(
    '  Note: previewSql() never touches the database — these timings\n'
    '  represent pure in-process graph traversal + SQL string construction.',
  );
}
