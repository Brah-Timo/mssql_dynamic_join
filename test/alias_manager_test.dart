import 'package:mssql_dynamic_join/src/builder/alias_manager.dart';
import 'package:test/test.dart';

void main() {
  group('AliasManager', () {
    late AliasManager am;

    setUp(() {
      am = AliasManager();
    });

    test('first registration returns the table name itself', () {
      expect(am.register('orders'), equals('orders'));
    });

    test('second registration of the same table returns tableName_2', () {
      am.register('employees');
      final alias2 = am.register('employees');
      expect(alias2, equals('employees_2'));
    });

    test('third registration returns tableName_3', () {
      am.register('employees');
      am.register('employees');
      final alias3 = am.register('employees');
      expect(alias3, equals('employees_3'));
    });

    test('each registration of the same table returns a new unique alias', () {
      final a1 = am.register('orders');
      final a2 = am.register('orders');
      // First occurrence keeps the plain name; second gets a suffix
      expect(a1, equals('orders'));
      expect(a2, equals('orders_2'));
    });

    test('getAlias returns the first (canonical) registered alias', () {
      am.register('customers');
      expect(am.getAlias('customers'), equals('customers'));
    });

    test('getAlias returns null for unregistered table', () {
      expect(am.getAlias('unknown'), isNull);
    });

    test('allAliases contains all registered tables', () {
      am
        ..register('orders')
        ..register('customers')
        ..register('products');
      expect(am.allAliases.keys, containsAll(['orders', 'customers', 'products']));
    });

    test('reset() clears all state', () {
      am.register('orders');
      am.reset();
      expect(am.getAlias('orders'), isNull);
      // After reset, first registration returns plain name again
      expect(am.register('orders'), equals('orders'));
    });

    test('different tables do not interfere', () {
      expect(am.register('orders'), equals('orders'));
      expect(am.register('customers'), equals('customers'));
      // Second registration of 'orders' gets a suffix
      expect(am.register('orders'), equals('orders_2'));
    });
  });
}
