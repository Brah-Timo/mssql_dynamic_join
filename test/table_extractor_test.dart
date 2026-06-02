import 'package:mssql_dynamic_join/src/builder/table_extractor.dart';
import 'package:test/test.dart';

void main() {
  group('TableExtractor', () {
    // ── Basic extraction ─────────────────────────────────────────────
    test('extracts table names from select list', () {
      final tables = TableExtractor.extract(
        rootTable: 'orders',
        select: ['orders.id', 'customers.name', 'products.title'],
      );
      expect(tables, containsAll(['customers', 'products']));
      expect(tables, isNot(contains('orders'))); // root excluded
    });

    test('excludes root table from result', () {
      final tables = TableExtractor.extract(
        rootTable: 'orders',
        select: ['orders.id', 'orders.total'],
      );
      expect(tables, isEmpty);
    });

    test('extracts tables from where map keys', () {
      final tables = TableExtractor.extract(
        rootTable: 'orders',
        select: ['orders.id'],
        where: {'customers.city': 'Riyadh'},
      );
      expect(tables, contains('customers'));
    });

    test('extracts tables from groupBy list', () {
      final tables = TableExtractor.extract(
        rootTable: 'orders',
        select: ['COUNT(*) as cnt'],
        groupBy: ['customers.city'],
      );
      expect(tables, contains('customers'));
    });

    test('extracts tables from having map keys', () {
      final tables = TableExtractor.extract(
        rootTable: 'orders',
        select: ['COUNT(*) as cnt'],
        groupBy: ['customers.city'],
        having: {'customers.city': 'Jeddah'},
      );
      expect(tables, contains('customers'));
    });

    // ── Deduplication ────────────────────────────────────────────────
    test('deduplicates tables referenced in multiple places', () {
      final tables = TableExtractor.extract(
        rootTable: 'orders',
        select: ['customers.name'],
        where: {'customers.city': 'Riyadh'},
        groupBy: ['customers.city'],
      );
      // Should only appear once
      expect(tables.where((String t) => t == 'customers'), hasLength(1));
    });

    // ── Aggregate expressions ────────────────────────────────────────
    test('does not extract SUM/COUNT as table names', () {
      final tables = TableExtractor.extract(
        rootTable: 'orders',
        select: [
          'SUM(order_items.qty) as total',
          'COUNT(*) as cnt',
        ],
      );
      expect(tables, isNot(contains('SUM')));
      expect(tables, isNot(contains('COUNT')));
    });

    test('bare columns without table prefix are ignored', () {
      final tables = TableExtractor.extract(
        rootTable: 'orders',
        select: ['id', 'total'],
      );
      expect(tables, isEmpty);
    });

    // ── Direction keywords in orderBy ─────────────────────────────────
    test('strips ASC/DESC before extracting table', () {
      final tables = TableExtractor.extract(
        rootTable: 'orders',
        select: ['orders.id'],
        // groupBy supports direction-style strings
        groupBy: ['customers.city DESC'],
      );
      expect(tables, contains('customers'));
    });
  });
}
