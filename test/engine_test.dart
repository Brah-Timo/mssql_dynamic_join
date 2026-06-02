import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';
import 'package:test/test.dart';

import 'helpers/mock_adapter.dart';

// ─── Shared fixture ───────────────────────────────────────────────────────────

EngineConfig _baseConfig() => EngineConfig(
      connectionString:
          'Server=127.0.0.1;Database=TestDB;User=sa;Password=Test!',
      relations: {
        'orders': {
          'customer': Relation('customers', 'customer_id', 'id'),
          'items': Relation('order_items', 'order_id', 'order_id'),
        },
        'order_items': {
          'product': Relation('products', 'product_id', 'id'),
        },
        'products': {
          'category': Relation('categories', 'category_id', 'id'),
        },
      },
    );

Future<(MSSQLJoinEngine, MockAdapter)> _buildEngine({
  Future<List<Map<String, dynamic>>> Function(
          String sql, Map<String, dynamic> params)?
      onExecute,
}) async {
  final mock = MockAdapter(onExecute: onExecute);
  final engine = MSSQLJoinEngine(
    config: _baseConfig(),
    adapterFactory: () => mock,
  );
  await engine.initialize();
  return (engine, mock);
}

// ─── Tests ───────────────────────────────────────────────────────────────────

void main() {
  group('MSSQLJoinEngine', () {
    // ── initialization ───────────────────────────────────────────────
    group('initialization', () {
      test('isInitialized is false before initialize()', () {
        final engine = MSSQLJoinEngine(
          config: _baseConfig(),
          adapterFactory: MockAdapter.new,
        );
        expect(engine.isInitialized, isFalse);
      });

      test('isInitialized is true after initialize()', () async {
        final (engine, _) = await _buildEngine();
        expect(engine.isInitialized, isTrue);
        await engine.dispose();
      });

      test('initialize() is idempotent', () async {
        final (engine, _) = await _buildEngine();
        await engine.initialize(); // second call — should not throw
        expect(engine.isInitialized, isTrue);
        await engine.dispose();
      });
    });

    // ── registeredTables ─────────────────────────────────────────────
    test('registeredTables contains all declared tables', () async {
      final (engine, _) = await _buildEngine();
      expect(
        engine.registeredTables,
        containsAll([
          'orders',
          'customers',
          'order_items',
          'products',
          'categories',
        ]),
      );
      await engine.dispose();
    });

    // ── query() ──────────────────────────────────────────────────────
    group('query()', () {
      test('returns rows from mock adapter', () async {
        final (engine, _) = await _buildEngine(
          onExecute: (_, __) async => [
            {'id': 1, 'name': 'Alice'},
            {'id': 2, 'name': 'Bob'},
          ],
        );

        final rows = await engine.query(
          select: ['orders.id', 'customers.name'],
          from: 'orders',
        );

        expect(rows, hasLength(2));
        expect(rows.first['name'], equals('Alice'));
        await engine.dispose();
      });

      test('generates INNER JOIN when customers is referenced', () async {
        final (engine, mock) = await _buildEngine();

        await engine.query(
          select: ['orders.id', 'customers.name'],
          from: 'orders',
        );

        expect(mock.capturedSql.first, contains('INNER JOIN [customers]'));
        await engine.dispose();
      });

      test('generates multi-hop JOINs automatically', () async {
        final (engine, mock) = await _buildEngine();

        await engine.query(
          select: [
            'orders.id',
            'products.name',
            'SUM(order_items.qty) as total_qty',
          ],
          from: 'orders',
          groupBy: ['orders.id', 'products.name'],
        );

        final sql = mock.capturedSql.first;
        expect(sql, contains('INNER JOIN [order_items]'));
        expect(sql, contains('INNER JOIN [products]'));
        await engine.dispose();
      });

      test('applies WHERE clause with parameters', () async {
        final (engine, mock) = await _buildEngine();

        await engine.query(
          select: ['orders.id'],
          from: 'orders',
          where: {'orders.status': 'paid'},
        );

        final sql = mock.capturedSql.first;
        final params = mock.capturedParams.first;
        expect(sql, contains('WHERE'));
        expect(params.values, contains('paid'));
        await engine.dispose();
      });

      test('applies ORDER BY clause', () async {
        final (engine, mock) = await _buildEngine();

        await engine.query(
          select: ['orders.id'],
          from: 'orders',
          orderBy: ['orders.id DESC'],
        );

        expect(
          mock.capturedSql.first,
          contains('ORDER BY [orders].[id] DESC'),
        );
        await engine.dispose();
      });

      test('applies pagination: OFFSET + FETCH NEXT', () async {
        final (engine, mock) = await _buildEngine();

        await engine.query(
          select: ['orders.id'],
          from: 'orders',
          orderBy: ['orders.id ASC'],
          limit: 10,
          offset: 20,
        );

        final sql = mock.capturedSql.first;
        expect(sql, contains('OFFSET 20 ROWS'));
        expect(sql, contains('FETCH NEXT 10 ROWS ONLY'));
        await engine.dispose();
      });
    });

    // ── first() ──────────────────────────────────────────────────────
    group('first()', () {
      test('returns first row when rows exist', () async {
        final (engine, _) = await _buildEngine(
          onExecute: (_, __) async => [
            {'id': 1},
            {'id': 2},
          ],
        );

        final row = await engine.first(
          select: ['orders.id'],
          from: 'orders',
        );

        expect(row, isNotNull);
        expect(row!['id'], equals(1));
        await engine.dispose();
      });

      test('returns null when no rows match', () async {
        final (engine, _) = await _buildEngine(
          onExecute: (_, __) async => [],
        );

        final row = await engine.first(
          select: ['orders.id'],
          from: 'orders',
        );

        expect(row, isNull);
        await engine.dispose();
      });

      test('applies TOP 1 in generated SQL', () async {
        final (engine, mock) = await _buildEngine();

        await engine.first(
          select: ['orders.id'],
          from: 'orders',
        );

        expect(mock.capturedSql.first, contains('TOP 1'));
        await engine.dispose();
      });
    });

    // ── count() ──────────────────────────────────────────────────────
    group('count()', () {
      test('returns integer count', () async {
        final (engine, _) = await _buildEngine(
          onExecute: (_, __) async => [
            {'_cnt': 42},
          ],
        );

        final n = await engine.count(from: 'orders');
        expect(n, equals(42));
        await engine.dispose();
      });

      test('returns 0 for empty result', () async {
        final (engine, _) = await _buildEngine(
          onExecute: (_, __) async => [],
        );

        final n = await engine.count(from: 'orders');
        expect(n, equals(0));
        await engine.dispose();
      });

      test('generates COUNT(*) AS _cnt', () async {
        final (engine, mock) = await _buildEngine();

        await engine.count(from: 'orders');

        expect(mock.capturedSql.first, contains('COUNT(*)'));
        await engine.dispose();
      });
    });

    // ── exists() ─────────────────────────────────────────────────────
    group('exists()', () {
      test('returns true when count > 0', () async {
        final (engine, _) = await _buildEngine(
          onExecute: (_, __) async => [
            {'_cnt': 5},
          ],
        );

        final exists = await engine.exists(
          from: 'orders',
          where: {'orders.status': 'paid'},
        );

        expect(exists, isTrue);
        await engine.dispose();
      });

      test('returns false when count == 0', () async {
        final (engine, _) = await _buildEngine(
          onExecute: (_, __) async => [
            {'_cnt': 0},
          ],
        );

        final exists = await engine.exists(
          from: 'orders',
          where: {'orders.status': 'nonexistent'},
        );

        expect(exists, isFalse);
        await engine.dispose();
      });
    });

    // ── previewSql() ─────────────────────────────────────────────────
    group('previewSql()', () {
      test('returns SQL without executing it', () async {
        final mock = MockAdapter(
          onExecute: (_, __) async => throw Exception('Should not be called'),
        );
        final engine = MSSQLJoinEngine(
          config: _baseConfig(),
          adapterFactory: () => mock,
        );

        final sql = engine.previewSql(
          select: ['orders.id', 'customers.name'],
          from: 'orders',
        );

        expect(sql, contains('SELECT'));
        expect(sql, contains('FROM [orders]'));
        expect(mock.capturedSql, isEmpty); // no DB call
      });
    });

    // ── rawQuery() ───────────────────────────────────────────────────
    test('rawQuery passes SQL verbatim to adapter', () async {
      final (engine, mock) = await _buildEngine();
      const customSql = 'SELECT TOP 5 * FROM orders WHERE id = @id';
      await engine.rawQuery(customSql, {'@id': 1});
      expect(mock.capturedSql.first, equals(customSql));
      await engine.dispose();
    });

    // ── MSSQLJoinEngine.create ────────────────────────────────────────
    test('factory .create() works like the primary constructor', () async {
      final mock = MockAdapter();
      final engine = MSSQLJoinEngine.create(
        connectionString:
            'Server=127.0.0.1;Database=TestDB;User=sa;Password=Test!',
        relations: {
          'orders': {
            'customer': Relation('customers', 'customer_id', 'id'),
          },
        },
        adapterFactory: () => mock,
      );
      await engine.initialize();
      expect(engine.isInitialized, isTrue);
      await engine.dispose();
    });

    // ── dispose ──────────────────────────────────────────────────────
    test('dispose() sets isInitialized to false', () async {
      final (engine, _) = await _buildEngine();
      await engine.dispose();
      expect(engine.isInitialized, isFalse);
    });

    // ── EngineConfig validation ──────────────────────────────────────
    group('EngineConfig.validate()', () {
      test('throws ArgumentError for empty connection string', () {
        expect(
          () => EngineConfig(
            connectionString: '',
            relations: {
              'orders': {
                'c': Relation('customers', 'customer_id', 'id'),
              },
            },
          ).validate(),
          throwsArgumentError,
        );
      });

      test('throws ArgumentError for empty relations map', () {
        expect(
          () => EngineConfig(
            connectionString: 'Server=127.0.0.1;Database=D;User=sa;Password=P',
            relations: <String, Map<String, Relation>>{},
          ).validate(),
          throwsArgumentError,
        );
      });

      test('throws ArgumentError for poolSize < 1', () {
        expect(
          () => EngineConfig(
            connectionString: 'Server=127.0.0.1;Database=D;User=sa;Password=P',
            relations: {
              'orders': {
                'c': Relation('customers', 'customer_id', 'id'),
              },
            },
            poolSize: 0,
          ).validate(),
          throwsArgumentError,
        );
      });
    });
  });
}
