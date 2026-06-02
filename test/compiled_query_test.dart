import 'package:mssql_dynamic_join/src/builder/join_graph.dart';
import 'package:mssql_dynamic_join/src/builder/join_path_cache.dart';
import 'package:mssql_dynamic_join/src/builder/join_resolver.dart';
import 'package:mssql_dynamic_join/src/engine/compiled_query.dart';
import 'package:mssql_dynamic_join/src/models/query_options.dart';
import 'package:mssql_dynamic_join/src/models/relation.dart';
import 'package:test/test.dart';

void main() {
  group('CompiledQuery', () {
    late JoinResolver resolver;

    setUp(() {
      final graph = JoinGraph()
        ..build({
          'orders': {
            'customer': Relation('customers', 'customer_id', 'id'),
          },
        });
      resolver = JoinResolver(graph, cache: JoinPathCache(maxSize: 0));
    });

    test('compile() produces SQL template', () {
      final options = QueryOptions(
        select: ['orders.id', 'customers.name'],
        from: 'orders',
        where: {'orders.status': 'paid'},
      );
      final compiled = CompiledQuery.compile(resolver: resolver, options: options);
      expect(compiled.sqlTemplate, contains('FROM [orders]'));
      expect(compiled.sqlTemplate, contains('INNER JOIN [customers]'));
    });

    test('joinNodes are populated', () {
      final options = QueryOptions(
        select: ['orders.id', 'customers.name'],
        from: 'orders',
      );
      final compiled = CompiledQuery.compile(resolver: resolver, options: options);
      expect(compiled.joinNodes, hasLength(1));
      expect(compiled.joinNodes.first.tableName, equals('customers'));
    });

    test('rootTable is correct', () {
      final compiled = CompiledQuery.compile(
        resolver: resolver,
        options: QueryOptions(select: ['orders.id'], from: 'orders'),
      );
      expect(compiled.rootTable, equals('orders'));
    });

    test('compiledAt is recent', () {
      final before = DateTime.now();
      final compiled = CompiledQuery.compile(
        resolver: resolver,
        options: QueryOptions(select: ['orders.id'], from: 'orders'),
      );
      expect(compiled.compiledAt.isAfter(before) || compiled.compiledAt == before, isTrue);
    });

    test('buildWithParams returns merged params', () {
      final options = QueryOptions(
        select: ['orders.id'],
        from: 'orders',
        where: {'orders.status': 'paid'},
      );
      final compiled = CompiledQuery.compile(resolver: resolver, options: options);
      final (:sql, :params) =
          compiled.buildWithParams({'@w_0': 'shipped'});
      expect(sql, equals(compiled.sqlTemplate));
      expect(params['@w_0'], equals('shipped'));
    });

    test('buildWithParams without overrides returns defaultParams', () {
      final options = QueryOptions(
        select: ['orders.id'],
        from: 'orders',
        where: {'orders.status': 'paid'},
      );
      final compiled = CompiledQuery.compile(resolver: resolver, options: options);
      final (:sql, :params) = compiled.buildWithParams();
      expect(params, equals(compiled.defaultParams));
      expect(sql, equals(compiled.sqlTemplate));
    });

    test('summary includes all sections', () {
      final compiled = CompiledQuery.compile(
        resolver: resolver,
        options: QueryOptions(
          select: ['orders.id', 'customers.name'],
          from: 'orders',
        ),
      );
      final summary = compiled.summary;
      expect(summary, contains('CompiledQuery'));
      expect(summary, contains('JOIN chain'));
      expect(summary, contains('SQL template'));
    });

    test('toString() is brief', () {
      final compiled = CompiledQuery.compile(
        resolver: resolver,
        options: QueryOptions(select: ['orders.id'], from: 'orders'),
      );
      expect(compiled.toString(), contains('orders'));
    });
  });
}
