import 'package:mssql_dynamic_join/src/builder/sql_builder.dart';
import 'package:mssql_dynamic_join/src/exceptions/query_build_error.dart';
import 'package:mssql_dynamic_join/src/models/join_node.dart';
import 'package:mssql_dynamic_join/src/models/join_type.dart';
import 'package:mssql_dynamic_join/src/models/query_options.dart';
import 'package:mssql_dynamic_join/src/models/relation.dart';
import 'package:test/test.dart';

// ─── Helpers ─────────────────────────────────────────────────────────────────

({String sql, Map<String, dynamic> params}) buildSql({
  required List<String> select,
  required String from,
  List<JoinNode> joinNodes = const [],
  Map<String, dynamic>? where,
  List<String>? groupBy,
  List<String>? orderBy,
  Map<String, dynamic>? having,
  int? limit,
  int? offset,
}) {
  return SqlBuilder(
    options: QueryOptions(
      select: select,
      from: from,
      where: where,
      groupBy: groupBy,
      orderBy: orderBy,
      having: having,
      limit: limit,
      offset: offset,
    ),
    joinNodes: joinNodes,
    rootTable: from,
  ).build();
}

// ─── Tests ───────────────────────────────────────────────────────────────────

void main() {
  group('SqlBuilder', () {
    // ── SELECT ───────────────────────────────────────────────────────
    group('SELECT clause', () {
      test('qualifies table.column references', () {
        final (:sql, :params) = buildSql(
          select: ['orders.id', 'orders.total'],
          from: 'orders',
        );
        expect(sql, contains('[orders].[id]'));
        expect(sql, contains('[orders].[total]'));
      });

      test('passes aggregate expressions through verbatim', () {
        final (:sql, params: _) = buildSql(
          select: ['SUM(order_items.qty * order_items.price) as revenue'],
          from: 'orders',
        );
        expect(sql, contains('SUM(order_items.qty * order_items.price) as revenue'));
      });

      test('supports wildcard: orders.*', () {
        final (:sql, params: _) = buildSql(
          select: ['orders.*'],
          from: 'orders',
        );
        expect(sql, contains('[orders].*'));
      });

      test('applies TOP when limit is set without offset', () {
        final (:sql, params: _) = buildSql(
          select: ['orders.id'],
          from: 'orders',
          limit: 10,
        );
        expect(sql, contains('TOP 10'));
        expect(sql, isNot(contains('OFFSET')));
      });

      test('throws QueryBuildError when select is empty', () {
        expect(
          () => buildSql(select: [], from: 'orders'),
          throwsA(isA<QueryBuildError>()),
        );
      });
    });

    // ── FROM ─────────────────────────────────────────────────────────
    test('FROM clause uses the root table', () {
      final (:sql, params: _) = buildSql(
        select: ['orders.id'],
        from: 'orders',
      );
      expect(sql, contains('FROM [orders]'));
    });

    // ── JOIN ─────────────────────────────────────────────────────────
    group('JOIN clauses', () {
      test('generates INNER JOIN', () {
        final node = JoinNode(
          tableName: 'customers',
          alias: 'customers',
          parentAlias: 'orders',
          relationFromParent:
              Relation('customers', 'customer_id', 'id'),
        );

        final (:sql, params: _) = buildSql(
          select: ['orders.id', 'customers.name'],
          from: 'orders',
          joinNodes: [node],
        );

        expect(sql, contains('INNER JOIN [customers] AS [customers]'));
        expect(
          sql,
          contains('ON [orders].[customer_id] = [customers].[id]'),
        );
      });

      test('generates LEFT JOIN', () {
        final node = JoinNode(
          tableName: 'customers',
          alias: 'customers',
          parentAlias: 'orders',
          relationFromParent: Relation(
            'customers',
            'customer_id',
            'id',
            joinType: JoinType.left,
          ),
        );

        final (:sql, params: _) = buildSql(
          select: ['orders.id'],
          from: 'orders',
          joinNodes: [node],
        );

        expect(sql, contains('LEFT JOIN'));
      });

      test('generates multiple JOINs in order', () {
        final node1 = JoinNode(
          tableName: 'customers',
          alias: 'customers',
          parentAlias: 'orders',
          relationFromParent: Relation('customers', 'customer_id', 'id'),
        );
        final node2 = JoinNode(
          tableName: 'order_items',
          alias: 'order_items',
          parentAlias: 'orders',
          relationFromParent:
              Relation('order_items', 'order_id', 'order_id'),
        );

        final (:sql, params: _) = buildSql(
          select: ['orders.id', 'customers.name'],
          from: 'orders',
          joinNodes: [node1, node2],
        );

        final customersPos = sql.indexOf('INNER JOIN [customers]');
        final itemsPos = sql.indexOf('INNER JOIN [order_items]');
        expect(customersPos < itemsPos, isTrue);
      });
    });

    // ── WHERE ─────────────────────────────────────────────────────────
    group('WHERE clause', () {
      test('generates equality condition', () {
        final (:sql, :params) = buildSql(
          select: ['orders.id'],
          from: 'orders',
          where: {'orders.status': 'paid'},
        );
        expect(sql, contains('WHERE [orders].[status] = @w_0'));
        expect(params['@w_0'], equals('paid'));
      });

      test('generates IS NULL condition', () {
        final (:sql, params: _) = buildSql(
          select: ['orders.id'],
          from: 'orders',
          where: {'orders.deleted_at': null},
        );
        expect(sql, contains('[orders].[deleted_at] IS NULL'));
      });

      test('does not emit WHERE clause when where is null', () {
        final (:sql, params: _) = buildSql(
          select: ['orders.id'],
          from: 'orders',
        );
        expect(sql, isNot(contains('WHERE')));
      });
    });

    // ── GROUP BY ─────────────────────────────────────────────────────
    test('generates GROUP BY clause', () {
      final (:sql, params: _) = buildSql(
        select: ['customers.city', 'COUNT(*) AS cnt'],
        from: 'orders',
        groupBy: ['customers.city'],
      );
      expect(sql, contains('GROUP BY [customers].[city]'));
    });

    // ── HAVING ───────────────────────────────────────────────────────
    test('generates HAVING clause with parameter', () {
      final (:sql, :params) = buildSql(
        select: ['customers.city', 'COUNT(*) AS cnt'],
        from: 'orders',
        groupBy: ['customers.city'],
        having: {'cnt': 5},
      );
      expect(sql, contains('HAVING'));
      expect(params, isNotEmpty);
    });

    // ── ORDER BY ─────────────────────────────────────────────────────
    group('ORDER BY clause', () {
      test('qualifies column with direction', () {
        final (:sql, params: _) = buildSql(
          select: ['orders.id'],
          from: 'orders',
          orderBy: ['orders.total DESC'],
        );
        expect(sql, contains('ORDER BY [orders].[total] DESC'));
      });

      test('handles multiple ORDER BY columns', () {
        final (:sql, params: _) = buildSql(
          select: ['orders.id'],
          from: 'orders',
          orderBy: ['customers.city ASC', 'orders.total DESC'],
        );
        expect(sql, contains('[customers].[city] ASC'));
        expect(sql, contains('[orders].[total] DESC'));
      });
    });

    // ── PAGINATION ───────────────────────────────────────────────────
    group('Pagination', () {
      test('generates OFFSET / FETCH NEXT for limit + offset', () {
        final (:sql, params: _) = buildSql(
          select: ['orders.id'],
          from: 'orders',
          orderBy: ['orders.id ASC'],
          limit: 10,
          offset: 20,
        );
        expect(sql, contains('OFFSET 20 ROWS'));
        expect(sql, contains('FETCH NEXT 10 ROWS ONLY'));
        expect(sql, isNot(contains('TOP')));
      });

      test('offset without orderBy throws QueryBuildError', () {
        expect(
          () => buildSql(
            select: ['orders.id'],
            from: 'orders',
            offset: 10,
          ),
          throwsA(isA<QueryBuildError>()),
        );
      });
    });
  });
}
