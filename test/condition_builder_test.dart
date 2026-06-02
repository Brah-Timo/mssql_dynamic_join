import 'package:mssql_dynamic_join/src/exceptions/query_build_error.dart';
import 'package:mssql_dynamic_join/src/helpers/condition_builder.dart';
import 'package:mssql_dynamic_join/src/helpers/conditions.dart';
import 'package:test/test.dart';

void main() {
  group('ConditionBuilder', () {
    // ── Equality ─────────────────────────────────────────────────────
    group('equality (= @p)', () {
      test('String value generates equality condition', () {
        final (clause, params) = ConditionBuilder.build(
          conditions: {'orders.status': 'paid'},
        );
        expect(clause, contains('[orders].[status] = @p_0'));
        expect(params['@p_0'], equals('paid'));
      });

      test('int value generates equality condition', () {
        final (clause, params) = ConditionBuilder.build(
          conditions: {'orders.id': 42},
        );
        expect(clause, contains('@p_0'));
        expect(params['@p_0'], equals(42));
      });

      test('bool true converts to 1', () {
        final (_, params) = ConditionBuilder.build(
          conditions: {'orders.active': true},
        );
        expect(params.values.first, equals(1));
      });

      test('bool false converts to 0', () {
        final (_, params) = ConditionBuilder.build(
          conditions: {'orders.active': false},
        );
        expect(params.values.first, equals(0));
      });
    });

    // ── NULL ─────────────────────────────────────────────────────────
    group('null / notNull', () {
      test('null value generates IS NULL', () {
        final (clause, params) = ConditionBuilder.build(
          conditions: {'orders.deleted_at': null},
        );
        expect(clause, contains('IS NULL'));
        expect(params, isEmpty);
      });

      test('notNull sentinel generates IS NOT NULL', () {
        final (clause, params) = ConditionBuilder.build(
          conditions: {'orders.shipped_at': notNull},
        );
        expect(clause, contains('IS NOT NULL'));
        expect(params, isEmpty);
      });
    });

    // ── BETWEEN ──────────────────────────────────────────────────────
    group('between()', () {
      test('generates BETWEEN @start AND @end', () {
        final (clause, params) = ConditionBuilder.build(
          conditions: {
            'orders.total': between(100, 500),
          },
        );
        expect(clause, contains('BETWEEN'));
        expect(clause, contains('AND'));
        expect(params.values, containsAll([100, 500]));
      });

      test('DateTime between converts to ISO 8601 strings', () {
        final start = DateTime(2026, 4, 1);
        final end = DateTime(2026, 4, 30);
        final (_, params) = ConditionBuilder.build(
          conditions: {
            'orders.order_date': between(start, end),
          },
        );
        expect(params.values.any((dynamic v) => '$v'.contains('2026-04-01')), isTrue);
        expect(params.values.any((dynamic v) => '$v'.contains('2026-04-30')), isTrue);
      });
    });

    // ── LIKE ─────────────────────────────────────────────────────────
    group('like() / notLike()', () {
      test('generates LIKE @p', () {
        final (clause, params) = ConditionBuilder.build(
          conditions: {'customers.email': like('%@gmail.com')},
        );
        expect(clause, contains('LIKE @p_0'));
        expect(params['@p_0'], equals('%@gmail.com'));
      });

      test('generates NOT LIKE @p', () {
        final (clause, params) = ConditionBuilder.build(
          conditions: {'customers.email': notLike('%@spam.com')},
        );
        expect(clause, contains('NOT LIKE @p_0'));
        expect(params['@p_0'], equals('%@spam.com'));
      });
    });

    // ── Comparison ───────────────────────────────────────────────────
    group('comparison operators', () {
      test('gt() generates > @p', () {
        final (clause, _) = ConditionBuilder.build(
          conditions: {'orders.total': gt(100)},
        );
        expect(clause, contains('> @p_0'));
      });

      test('lt() generates < @p', () {
        final (clause, _) = ConditionBuilder.build(
          conditions: {'orders.total': lt(1000)},
        );
        expect(clause, contains('< @p_0'));
      });

      test('gte() generates >= @p', () {
        final (clause, _) = ConditionBuilder.build(
          conditions: {'orders.total': gte(500)},
        );
        expect(clause, contains('>= @p_0'));
      });

      test('lte() generates <= @p', () {
        final (clause, _) = ConditionBuilder.build(
          conditions: {'orders.total': lte(999)},
        );
        expect(clause, contains('<= @p_0'));
      });

      test('neq() generates <> @p', () {
        final (clause, _) = ConditionBuilder.build(
          conditions: {'orders.status': neq('cancelled')},
        );
        expect(clause, contains('<> @p_0'));
      });
    });

    // ── IN ───────────────────────────────────────────────────────────
    group('list (IN)', () {
      test('generates IN (@p0, @p1, @p2)', () {
        final (clause, params) = ConditionBuilder.build(
          conditions: {
            'orders.status': ['paid', 'shipped', 'delivered'],
          },
        );
        expect(clause, contains('IN ('));
        expect(params.values, containsAll(['paid', 'shipped', 'delivered']));
      });

      test('empty list generates always-false condition', () {
        final (clause, params) = ConditionBuilder.build(
          conditions: {'orders.status': <String>[]},
        );
        expect(clause, contains('1=0'));
        expect(params, isEmpty);
      });
    });

    // ── Multiple conditions ───────────────────────────────────────────
    group('multiple conditions', () {
      test('joins with AND', () {
        final (clause, _) = ConditionBuilder.build(
          conditions: {
            'orders.status': 'paid',
            'orders.total': gt(100),
          },
        );
        expect(clause, contains(' AND '));
      });

      test('assigns unique parameter names', () {
        final (_, params) = ConditionBuilder.build(
          conditions: {
            'orders.status': 'paid',
            'orders.total': gt(100),
            'customers.city': 'Riyadh',
          },
        );
        // All three parameter names must be distinct
        expect(params.keys.toSet(), hasLength(3));
      });
    });

    // ── Column qualification ─────────────────────────────────────────
    group('column qualification', () {
      test('table.column → [table].[column]', () {
        final (clause, _) = ConditionBuilder.build(
          conditions: {'orders.status': 'paid'},
        );
        expect(clause, contains('[orders].[status]'));
      });

      test('bare column → [column]', () {
        final (clause, _) = ConditionBuilder.build(
          conditions: {'status': 'paid'},
        );
        expect(clause, contains('[status]'));
      });
    });

    // ── Custom prefix ────────────────────────────────────────────────
    test('paramPrefix changes generated parameter names', () {
      final (clause, params) = ConditionBuilder.build(
        conditions: {'orders.id': 1},
        paramPrefix: 'myprefix',
      );
      expect(clause, contains('@myprefix_0'));
      expect(params.containsKey('@myprefix_0'), isTrue);
    });

    // ── Error handling ───────────────────────────────────────────────
    test('unsupported value type throws QueryBuildError', () {
      expect(
        () => ConditionBuilder.build(
          conditions: {'orders.data': Object()},
        ),
        throwsA(isA<QueryBuildError>()),
      );
    });

    // ── Empty map ────────────────────────────────────────────────────
    test('empty conditions map returns "1=1" clause', () {
      final (clause, params) = ConditionBuilder.build(conditions: <String, dynamic>{});
      expect(clause, equals('1=1'));
      expect(params, isEmpty);
    });
  });
}
