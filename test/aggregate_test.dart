import 'package:mssql_dynamic_join/src/helpers/aggregate.dart';
import 'package:test/test.dart';

void main() {
  group('Aggregate DSL', () {
    group('sum()', () {
      test('generates SUM() without alias', () {
        expect(sum('order_items.amount').sql, equals('SUM([order_items].[amount])'));
      });

      test('generates SUM() with alias', () {
        expect(
          sum('order_items.amount', as: 'revenue').sql,
          equals('SUM([order_items].[amount]) AS [revenue]'),
        );
      });

      test('.as() fluent modifier adds alias', () {
        expect(
          sum('order_items.amount').as('total').sql,
          equals('SUM([order_items].[amount]) AS [total]'),
        );
      });
    });

    group('avg()', () {
      test('generates AVG()', () {
        expect(avg('products.price').sql, equals('AVG([products].[price])'));
      });

      test('generates AVG() with alias', () {
        expect(
          avg('products.price', as: 'avg_price').sql,
          equals('AVG([products].[price]) AS [avg_price]'),
        );
      });
    });

    group('count()', () {
      test('COUNT(*) for wildcard', () {
        expect(count('*').sql, equals('COUNT(*)'));
      });

      test('COUNT(column)', () {
        expect(count('orders.id').sql, equals('COUNT([orders].[id])'));
      });

      test('COUNT(DISTINCT …)', () {
        expect(
          count('orders.customer_id').distinct().sql,
          equals('COUNT(DISTINCT [orders].[customer_id])'),
        );
      });
    });

    group('min() / max()', () {
      test('MIN()', () {
        expect(min('products.price').sql, equals('MIN([products].[price])'));
      });

      test('MAX()', () {
        expect(max('products.price').sql, equals('MAX([products].[price])'));
      });
    });

    group('stdev() / variance()', () {
      test('STDEV()', () {
        expect(stdev('orders.total').sql, equals('STDEV([orders].[total])'));
      });

      test('VAR()', () {
        expect(variance('orders.total').sql, equals('VAR([orders].[total])'));
      });
    });

    group('havingRef', () {
      test('returns bare aggregate without alias', () {
        expect(
          sum('order_items.amount', as: 'revenue').havingRef,
          equals('SUM([order_items].[amount])'),
        );
      });
    });

    group('resultKey', () {
      test('returns alias when set', () {
        expect(sum('x', as: 'total').resultKey, equals('total'));
      });

      test('returns havingRef when no alias', () {
        expect(sum('x').resultKey, equals('SUM([x])'));
      });
    });

    group('bare column (no dot)', () {
      test('brackets bare column', () {
        expect(sum('amount').sql, equals('SUM([amount])'));
      });
    });

    group('toString()', () {
      test('toString returns sql', () {
        final agg = sum('orders.total', as: 'rev');
        expect(agg.toString(), equals(agg.sql));
      });
    });
  });
}
