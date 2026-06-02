import 'package:mssql_dynamic_join/src/builder/join_graph.dart';
import 'package:mssql_dynamic_join/src/models/join_type.dart';
import 'package:mssql_dynamic_join/src/models/relation.dart';
import 'package:test/test.dart';

void main() {
  group('JoinGraph', () {
    late JoinGraph graph;

    final relations = {
      'orders': {
        'customer': Relation('customers', 'customer_id', 'id'),
        'items': Relation('order_items', 'order_id', 'order_id'),
      },
      'order_items': {
        'product': Relation('products', 'product_id', 'id'),
      },
    };

    setUp(() {
      // Build without auto-reverse so forward-only tests remain valid
      graph = JoinGraph()..build(relations, autoReverseRelations: false);
    });

    // ── allTables ────────────────────────────────────────────────────
    group('allTables', () {
      test('registers all source and target tables', () {
        expect(
          graph.allTables,
          containsAll(['orders', 'customers', 'order_items', 'products']),
        );
      });

      test('does not include phantom tables', () {
        expect(graph.allTables, isNot(contains('invoices')));
      });
    });

    // ── hasDirectRelation ────────────────────────────────────────────
    group('hasDirectRelation', () {
      test('returns true for a declared forward edge', () {
        expect(graph.hasDirectRelation('orders', 'customers'), isTrue);
      });

      test('returns true for order_items → products', () {
        expect(
          graph.hasDirectRelation('order_items', 'products'),
          isTrue,
        );
      });

      test('returns false for a non-existing edge', () {
        expect(graph.hasDirectRelation('orders', 'products'), isFalse);
      });

      test('returns false for reverse direction when not declared', () {
        // only forward: orders → customers was declared;
        // auto-reverse is disabled in this group's setUp
        expect(graph.hasDirectRelation('customers', 'orders'), isFalse);
      });
    });

    // ── getEdgesFrom ─────────────────────────────────────────────────
    group('getEdgesFrom', () {
      test('returns exactly 2 edges from orders (auto-reverse disabled)', () {
        final edges = graph.getEdgesFrom('orders');
        expect(edges, hasLength(2));
      });

      test('returns 1 edge from order_items', () {
        final edges = graph.getEdgesFrom('order_items');
        expect(edges, hasLength(1));
        expect(edges.first.relation.targetTable, equals('products'));
      });

      test('returns empty list for leaf node (products, no auto-reverse)', () {
        // auto-reverse is disabled; products has no forward edges declared
        final edges = graph.getEdgesFrom('products');
        expect(edges, isEmpty);
      });
    });

    // ── directRelation ───────────────────────────────────────────────
    group('directRelation', () {
      test('returns the correct relation for orders → customers', () {
        final rel = graph.directRelation('orders', 'customers');
        expect(rel, isNotNull);
        expect(rel!.foreignKey, equals('customer_id'));
        expect(rel.referencedKey, equals('id'));
        expect(rel.joinType, equals(JoinType.inner));
      });

      test('returns null for non-existing edge', () {
        expect(graph.directRelation('orders', 'products'), isNull);
      });
    });

    // ── rebuild ──────────────────────────────────────────────────────
    test('can be rebuilt with a different relations map', () {
      graph.build(
        {
          'invoices': {
            'client': Relation('clients', 'client_id', 'id'),
          },
        },
        autoReverseRelations: false,
      );

      expect(graph.allTables, contains('invoices'));
      expect(graph.allTables, contains('clients'));
      expect(graph.allTables, isNot(contains('orders')));
    });

    // ── error before build ───────────────────────────────────────────
    test('throws StateError when queried before build', () {
      final fresh = JoinGraph();
      expect(() => fresh.allTables, throwsStateError);
    });
  });
}
