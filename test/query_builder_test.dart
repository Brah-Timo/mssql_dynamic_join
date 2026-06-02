import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';
import 'package:test/test.dart';

import 'helpers/mock_adapter.dart';

EngineConfig _config() => EngineConfig(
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
      },
    );

Future<MSSQLJoinEngine> buildEngine([MockAdapter? mock]) async {
  final adapter = mock ?? MockAdapter();
  final engine = MSSQLJoinEngine(
    config: _config(),
    adapterFactory: () => adapter,
  );
  await engine.initialize();
  return engine;
}

void main() {
  group('QueryBuilder (fluent API)', () {
    test('from() creates QueryBuilder', () {
      final engine = MSSQLJoinEngine(
        config: _config(),
        adapterFactory: MockAdapter.new,
      );
      final builder = engine.from('orders');
      expect(builder, isA<QueryBuilder>());
    });

    test('toSql() returns SQL without executing', () {
      final engine = MSSQLJoinEngine(
        config: _config(),
        adapterFactory: MockAdapter.new,
      );
      final sql = engine
          .from('orders')
          .select(['orders.id', 'customers.name'])
          .toSql();
      expect(sql, contains('FROM [orders]'));
      expect(sql, contains('SELECT'));
    });

    test('select() sets the column list', () {
      final engine = MSSQLJoinEngine(
        config: _config(),
        adapterFactory: MockAdapter.new,
      );
      final sql = engine.from('orders').select(['orders.id']).toSql();
      expect(sql, contains('[orders].[id]'));
    });

    test('addSelect() appends columns', () {
      final engine = MSSQLJoinEngine(
        config: _config(),
        adapterFactory: MockAdapter.new,
      );
      final sql = engine
          .from('orders')
          .select(['orders.id'])
          .addSelect(['customers.name'])
          .toSql();
      expect(sql, contains('[orders].[id]'));
      expect(sql, contains('[customers].[name]'));
    });

    test('limit() adds TOP clause', () {
      final engine = MSSQLJoinEngine(
        config: _config(),
        adapterFactory: MockAdapter.new,
      );
      final sql =
          engine.from('orders').select(['orders.id']).limit(5).toSql();
      expect(sql, contains('TOP 5'));
    });

    test('page() applies correct limit+offset', () {
      final engine = MSSQLJoinEngine(
        config: _config(),
        adapterFactory: MockAdapter.new,
      );
      final sql = engine
          .from('orders')
          .select(['orders.id'])
          .orderBy(['orders.id ASC'])
          .page(3, pageSize: 10)
          .toSql();
      expect(sql, contains('OFFSET 20 ROWS'));
      expect(sql, contains('FETCH NEXT 10 ROWS ONLY'));
    });

    test('builder is immutable — partial builders are safe to reuse', () {
      final engine = MSSQLJoinEngine(
        config: _config(),
        adapterFactory: MockAdapter.new,
      );
      final base = engine.from('orders').select(['orders.id', 'customers.name']);
      final paid = base.where({'orders.status': 'paid'});
      final pending = base.where({'orders.status': 'pending'});

      // Both are independent
      expect(paid.toSql(), contains('@'));
      expect(pending.toSql(), contains('@'));
      // Verify base is unchanged
      expect(base.toOptions().where, isNull);
    });

    test('fetch() calls engine.query and returns rows', () async {
      final mock = MockAdapter(
        onExecute: (_, __) async => [
          {'id': 1},
          {'id': 2},
        ],
      );
      final engine = await buildEngine(mock);
      final rows = await engine
          .from('orders')
          .select(['orders.id'])
          .fetch();
      expect(rows, hasLength(2));
      await engine.dispose();
    });

    test('fetchFirst() returns first row or null', () async {
      final mock = MockAdapter(
        onExecute: (_, __) async => [
          {'id': 7},
        ],
      );
      final engine = await buildEngine(mock);
      final row = await engine
          .from('orders')
          .select(['orders.id'])
          .fetchFirst();
      expect(row, isNotNull);
      expect(row!['id'], equals(7));
      await engine.dispose();
    });

    test('fetchCount() returns integer count', () async {
      final mock = MockAdapter(
        onExecute: (_, __) async => [
          {'_cnt': 42},
        ],
      );
      final engine = await buildEngine(mock);
      final n = await engine.from('orders').fetchCount();
      expect(n, equals(42));
      await engine.dispose();
    });

    test('fetchExists() returns true/false', () async {
      final mock = MockAdapter(
        onExecute: (_, __) async => [
          {'_cnt': 1},
        ],
      );
      final engine = await buildEngine(mock);
      final exists = await engine
          .from('orders')
          .where({'orders.status': 'paid'})
          .fetchExists();
      expect(exists, isTrue);
      await engine.dispose();
    });
  });
}
