import 'package:mssql_dynamic_join/src/builder/alias_manager.dart';
import 'package:mssql_dynamic_join/src/builder/join_graph.dart';
import 'package:mssql_dynamic_join/src/builder/join_path_cache.dart';
import 'package:mssql_dynamic_join/src/builder/join_resolver.dart';
import 'package:mssql_dynamic_join/src/models/join_node.dart';
import 'package:mssql_dynamic_join/src/models/relation.dart';
import 'package:test/test.dart';

void main() {
  group('Bidirectional relation resolution', () {
    late JoinGraph graph;
    late JoinResolver resolver;

    setUp(() {
      graph = JoinGraph()
        ..build(
          {
            'orders': {
              'customer': Relation('customers', 'customer_id', 'id'),
              'items': Relation('order_items', 'order_id', 'order_id'),
            },
            'order_items': {
              'product': Relation('products', 'product_id', 'id'),
            },
          },
          autoReverseRelations: true,
        );
      resolver = JoinResolver(graph, cache: JoinPathCache(maxSize: 0));
    });

    test('forward relation still resolves: orders → customers', () {
      final nodes = resolver.resolve(
        rootTable: 'orders',
        requiredTables: {'customers'},
        aliasManager: AliasManager(),
      );
      expect(nodes.first.tableName, equals('customers'));
    });

    test('reverse relation resolves: customers → orders', () {
      final nodes = resolver.resolve(
        rootTable: 'customers',
        requiredTables: {'orders'},
        aliasManager: AliasManager(),
      );
      final names = nodes.map((JoinNode n) => n.tableName).toList();
      expect(names, contains('orders'));
    });

    test('reverse multi-hop: products → orders', () {
      final nodes = resolver.resolve(
        rootTable: 'products',
        requiredTables: {'orders'},
        aliasManager: AliasManager(),
      );
      final names = nodes.map((JoinNode n) => n.tableName).toSet();
      // Must traverse order_items as bridge
      expect(names, contains('order_items'));
      expect(names, contains('orders'));
    });

    test('reverse chain: products → customers', () {
      final nodes = resolver.resolve(
        rootTable: 'products',
        requiredTables: {'customers'},
        aliasManager: AliasManager(),
      );
      final names = nodes.map((JoinNode n) => n.tableName).toSet();
      expect(names, contains('order_items'));
      expect(names, contains('orders'));
      expect(names, contains('customers'));
    });

    test('autoReverseRelations: false does not add reverse edges', () {
      final g2 = JoinGraph()
        ..build(
          {
            'orders': {
              'customer': Relation('customers', 'customer_id', 'id'),
            },
          },
          autoReverseRelations: false,
        );
      final r2 = JoinResolver(g2, cache: JoinPathCache(maxSize: 0));
      expect(
        () => r2.resolve(
          rootTable: 'customers',
          requiredTables: {'orders'},
          aliasManager: AliasManager(),
        ),
        throwsA(anything), // JoinResolutionError
      );
    });

    test('graph.hasAutoReverseRelations is true after build with auto-reverse', () {
      expect(graph.hasAutoReverseRelations, isTrue);
    });
  });
}
