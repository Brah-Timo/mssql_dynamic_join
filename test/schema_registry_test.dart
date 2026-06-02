import 'package:mssql_dynamic_join/src/exceptions/query_build_error.dart';
import 'package:mssql_dynamic_join/src/schema/schema_registry.dart';
import 'package:test/test.dart';

void main() {
  group('SchemaRegistry', () {
    late SchemaRegistry schema;

    setUp(() {
      schema = SchemaRegistry(
        tables: {
          'orders': ['id', 'customer_id', 'status', 'total', 'order_date'],
          'customers': ['id', 'name', 'email', 'city'],
          'order_items': ['id', 'order_id', 'product_id', 'qty', 'price'],
          'products': ['id', 'name', 'category_id', 'price'],
        },
      );
    });

    group('validateTable', () {
      test('passes for known table', () {
        expect(() => schema.validateTable('orders'), returnsNormally);
      });

      test('throws for unknown table', () {
        expect(
          () => schema.validateTable('invoices'),
          throwsA(isA<QueryBuildError>()),
        );
      });
    });

    group('validateColumn', () {
      test('passes for known table.column', () {
        expect(() => schema.validateColumn('orders', 'status'), returnsNormally);
      });

      test('throws for unknown column on known table', () {
        expect(
          () => schema.validateColumn('orders', 'non_existent'),
          throwsA(isA<QueryBuildError>()),
        );
      });

      test('throws for unknown table', () {
        expect(
          () => schema.validateColumn('invoices', 'id'),
          throwsA(isA<QueryBuildError>()),
        );
      });
    });

    group('validateRef', () {
      test('passes for table.column ref', () {
        expect(() => schema.validateRef('orders.status'), returnsNormally);
      });

      test('passes for table.* wildcard', () {
        expect(() => schema.validateRef('orders.*'), returnsNormally);
      });

      test('passes for bare column that exists in some table', () {
        expect(() => schema.validateRef('status'), returnsNormally);
      });

      test('throws for bare column in no table', () {
        expect(
          () => schema.validateRef('nonexistent_col'),
          throwsA(isA<QueryBuildError>()),
        );
      });
    });

    group('lookup', () {
      test('columnsForTable returns correct list', () {
        final cols = schema.columnsForTable('orders');
        expect(cols, containsAll(['id', 'customer_id', 'status', 'total']));
      });

      test('columnsForTable returns empty for unknown table', () {
        expect(schema.columnsForTable('unknown'), isEmpty);
      });

      test('tablesForColumn returns tables that have the column', () {
        final tables = schema.tablesForColumn('id');
        expect(
          tables,
          containsAll(['orders', 'customers', 'order_items', 'products']),
        );
      });

      test('tablesForColumn returns empty for unknown column', () {
        expect(schema.tablesForColumn('nonexistent'), isEmpty);
      });
    });

    group('hasTable / hasColumn', () {
      test('hasTable is true for registered table', () {
        expect(schema.hasTable('orders'), isTrue);
      });

      test('hasTable is false for unknown table', () {
        expect(schema.hasTable('invoices'), isFalse);
      });

      test('hasColumn is true for known table.column', () {
        expect(schema.hasColumn('orders', 'status'), isTrue);
      });

      test('hasColumn is false for unknown column', () {
        expect(schema.hasColumn('orders', 'unknown'), isFalse);
      });
    });

    group('statistics', () {
      test('tableCount is correct', () {
        expect(schema.tableCount, equals(4));
      });

      test('tableNames contains all tables', () {
        expect(
          schema.tableNames,
          containsAll(['orders', 'customers', 'order_items', 'products']),
        );
      });
    });
  });
}
