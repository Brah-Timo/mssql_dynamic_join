import 'package:mssql_dynamic_join/src/builder/join_path_cache.dart';
import 'package:mssql_dynamic_join/src/models/join_node.dart';
import 'package:mssql_dynamic_join/src/models/relation.dart';
import 'package:test/test.dart';

void main() {
  group('JoinPathCache', () {
    final dummyNode = JoinNode(
      tableName: 'customers',
      alias: 'customers',
      relationFromParent: Relation('customers', 'customer_id', 'id'),
      parentAlias: 'orders',
    );

    group('get/put', () {
      test('returns null for unknown key', () {
        final cache = JoinPathCache(maxSize: 10);
        expect(cache.get('orders|customers'), isNull);
      });

      test('returns stored value', () {
        final cache = JoinPathCache(maxSize: 10);
        cache.put('orders|customers', [dummyNode]);
        final result = cache.get('orders|customers');
        expect(result, isNotNull);
        expect(result!.first.tableName, equals('customers'));
      });

      test('size increases after put', () {
        final cache = JoinPathCache(maxSize: 10);
        cache.put('a', [dummyNode]);
        expect(cache.size, equals(1));
      });
    });

    group('LRU eviction', () {
      test('evicts LRU when maxSize exceeded', () {
        final cache = JoinPathCache(maxSize: 2);
        cache.put('key1', [dummyNode]);
        cache.put('key2', [dummyNode]);
        // Access key1 to make key2 the LRU
        cache.get('key1');
        // Adding key3 should evict key2 (LRU)
        cache.put('key3', [dummyNode]);
        expect(cache.get('key2'), isNull);
        expect(cache.get('key1'), isNotNull);
        expect(cache.get('key3'), isNotNull);
      });

      test('size stays at maxSize after eviction', () {
        final cache = JoinPathCache(maxSize: 3);
        cache.put('a', [dummyNode]);
        cache.put('b', [dummyNode]);
        cache.put('c', [dummyNode]);
        cache.put('d', [dummyNode]); // triggers eviction
        expect(cache.size, equals(3));
      });
    });

    group('disabled cache (maxSize: 0)', () {
      test('get always returns null', () {
        final cache = JoinPathCache(maxSize: 0);
        cache.put('key', [dummyNode]);
        expect(cache.get('key'), isNull);
      });

      test('size stays at 0', () {
        final cache = JoinPathCache(maxSize: 0);
        cache.put('key', [dummyNode]);
        expect(cache.size, equals(0));
      });
    });

    group('statistics', () {
      test('hit/miss counts are accurate', () {
        final cache = JoinPathCache(maxSize: 10);
        cache.put('k1', [dummyNode]);
        cache.get('k1'); // hit
        cache.get('k2'); // miss
        cache.get('k3'); // miss
        expect(cache.hits, equals(1));
        expect(cache.misses, equals(2));
        expect(cache.lookups, equals(3));
      });

      test('hitRatio is 0 before any lookups', () {
        final cache = JoinPathCache(maxSize: 10);
        expect(cache.hitRatio, equals(0.0));
      });

      test('resetStats clears counters without clearing data', () {
        final cache = JoinPathCache(maxSize: 10);
        cache.put('k', [dummyNode]);
        cache.get('k');
        cache.resetStats();
        expect(cache.hits, equals(0));
        expect(cache.misses, equals(0));
        expect(cache.size, equals(1)); // data still present
      });
    });

    group('clear / invalidate', () {
      test('clear removes all entries', () {
        final cache = JoinPathCache(maxSize: 10);
        cache.put('k1', [dummyNode]);
        cache.put('k2', [dummyNode]);
        cache.clear();
        expect(cache.size, equals(0));
      });

      test('invalidate removes entries containing tableName', () {
        final cache = JoinPathCache(maxSize: 10);
        cache.put('orders|customers', [dummyNode]);
        cache.put('orders|products', [dummyNode]);
        cache.invalidate('customers');
        expect(cache.get('orders|customers'), isNull);
        expect(cache.get('orders|products'), isNotNull);
      });
    });

    group('buildKey', () {
      test('produces stable key regardless of set order', () {
        final key1 = JoinPathCache.buildKey('orders', {'customers', 'products'});
        final key2 = JoinPathCache.buildKey('orders', {'products', 'customers'});
        expect(key1, equals(key2));
      });

      test('different roots produce different keys', () {
        final k1 = JoinPathCache.buildKey('orders', {'customers'});
        final k2 = JoinPathCache.buildKey('invoices', {'customers'});
        expect(k1, isNot(equals(k2)));
      });
    });
  });
}
