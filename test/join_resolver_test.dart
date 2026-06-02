import 'package:mssql_dynamic_join/src/builder/alias_manager.dart';
import 'package:mssql_dynamic_join/src/builder/join_graph.dart';
import 'package:mssql_dynamic_join/src/builder/join_resolver.dart';
import 'package:mssql_dynamic_join/src/exceptions/join_resolution_error.dart';
import 'package:mssql_dynamic_join/src/models/join_node.dart';
import 'package:mssql_dynamic_join/src/models/relation.dart';
import 'package:test/test.dart';

void main() {
  group('JoinResolver', () {
    late JoinResolver resolver;

    setUp(() {
      // Build without auto-reverse so forward-only test expectations remain valid
      final graph = JoinGraph()
        ..build(
          {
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
          autoReverseRelations: false,
        );
      resolver = JoinResolver(graph);
    });

    // ── Empty required set ───────────────────────────────────────────
    test('returns empty list when requiredTables is empty', () {
      final nodes = resolver.resolve(
        rootTable: 'orders',
        requiredTables: <String>{},
        aliasManager: AliasManager(),
      );
      expect(nodes, isEmpty);
    });

    // ── Single hop ───────────────────────────────────────────────────
    group('single-hop resolution', () {
      test('resolves orders → customers', () {
        final nodes = resolver.resolve(
          rootTable: 'orders',
          requiredTables: {'customers'},
          aliasManager: AliasManager(),
        );
        expect(nodes, hasLength(1));
        expect(nodes.first.tableName, equals('customers'));
        expect(nodes.first.parentAlias, equals('orders'));
      });

      test('resolves orders → order_items', () {
        final nodes = resolver.resolve(
          rootTable: 'orders',
          requiredTables: {'order_items'},
          aliasManager: AliasManager(),
        );
        expect(nodes, hasLength(1));
        expect(nodes.first.tableName, equals('order_items'));
      });
    });

    // ── Multi-hop ────────────────────────────────────────────────────
    group('multi-hop resolution', () {
      test('resolves orders → products via order_items (bridge)', () {
        final nodes = resolver.resolve(
          rootTable: 'orders',
          requiredTables: {'products'},
          aliasManager: AliasManager(),
        );
        final names = nodes.map((JoinNode n) => n.tableName).toList();
        // order_items is a required bridge
        expect(names, contains('order_items'));
        expect(names, contains('products'));
        // order_items must appear before products
        expect(
          names.indexOf('order_items') < names.indexOf('products'),
          isTrue,
        );
      });

      test('resolves orders → categories via order_items + products', () {
        final nodes = resolver.resolve(
          rootTable: 'orders',
          requiredTables: {'categories'},
          aliasManager: AliasManager(),
        );
        final names = nodes.map((JoinNode n) => n.tableName).toList();
        expect(names, containsAll(['order_items', 'products', 'categories']));
        // Chain order must be preserved
        expect(
          names.indexOf('order_items') < names.indexOf('products'),
          isTrue,
        );
        expect(
          names.indexOf('products') < names.indexOf('categories'),
          isTrue,
        );
      });

      test('resolves multiple required tables in one pass', () {
        final nodes = resolver.resolve(
          rootTable: 'orders',
          requiredTables: {'customers', 'products'},
          aliasManager: AliasManager(),
        );
        final names = nodes.map((JoinNode n) => n.tableName).toSet();
        expect(names, containsAll(['customers', 'order_items', 'products']));
      });
    });

    // ── Alias management ─────────────────────────────────────────────
    group('alias manager integration', () {
      test('assigns unique aliases via the provided AliasManager', () {
        final am = AliasManager();
        resolver.resolve(
          rootTable: 'orders',
          requiredTables: {'customers'},
          aliasManager: am,
        );
        // Root and target should both be registered
        expect(am.getAlias('orders'), equals('orders'));
        expect(am.getAlias('customers'), equals('customers'));
      });

      test('join node alias matches AliasManager output', () {
        final am = AliasManager();
        final nodes = resolver.resolve(
          rootTable: 'orders',
          requiredTables: {'customers'},
          aliasManager: am,
        );
        expect(nodes.first.alias, equals(am.getAlias('customers')));
      });
    });

    // ── Error handling ───────────────────────────────────────────────
    group('error handling', () {
      test('throws JoinResolutionError for an unregistered table', () {
        expect(
          () => resolver.resolve(
            rootTable: 'orders',
            requiredTables: {'invoices'},
            aliasManager: AliasManager(),
          ),
          throwsA(isA<JoinResolutionError>()),
        );
      });

      test('JoinResolutionError carries rootTable and unreachableTable', () {
        try {
          resolver.resolve(
            rootTable: 'orders',
            requiredTables: {'invoices'},
            aliasManager: AliasManager(),
          );
          fail('Expected JoinResolutionError');
        } on JoinResolutionError catch (e) {
          expect(e.rootTable, equals('orders'));
          expect(e.unreachableTable, equals('invoices'));
        }
      });
    });
  });
}
