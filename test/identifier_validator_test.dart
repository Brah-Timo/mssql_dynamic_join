import 'package:mssql_dynamic_join/src/exceptions/query_build_error.dart';
import 'package:mssql_dynamic_join/src/security/identifier_validator.dart';
import 'package:test/test.dart';

void main() {
  group('IdentifierValidator', () {
    group('validate()', () {
      test('accepts valid identifiers', () {
        expect(IdentifierValidator.validate('orders'), equals('orders'));
        expect(IdentifierValidator.validate('order_items'), equals('order_items'));
        expect(IdentifierValidator.validate('Table123'), equals('Table123'));
        expect(IdentifierValidator.validate('_private'), equals('_private'));
      });

      test('rejects empty identifier', () {
        expect(
          () => IdentifierValidator.validate(''),
          throwsA(isA<QueryBuildError>()),
        );
      });

      test('rejects identifier with spaces', () {
        expect(
          () => IdentifierValidator.validate('my table'),
          throwsA(isA<QueryBuildError>()),
        );
      });

      test('rejects SQL injection attempt', () {
        expect(
          () => IdentifierValidator.validate("orders]; DROP TABLE orders--"),
          throwsA(isA<QueryBuildError>()),
        );
      });

      test('rejects identifier starting with digit', () {
        expect(
          () => IdentifierValidator.validate('1orders'),
          throwsA(isA<QueryBuildError>()),
        );
      });

      test('rejects unknown identifier against allow-list', () {
        expect(
          () => IdentifierValidator.validate('invoices', {'orders', 'customers'}),
          throwsA(isA<QueryBuildError>()),
        );
      });

      test('accepts identifier in allow-list', () {
        expect(
          IdentifierValidator.validate('orders', {'orders', 'customers'}),
          equals('orders'),
        );
      });
    });

    group('escape()', () {
      test('wraps plain identifier in brackets', () {
        expect(IdentifierValidator.escape('orders'), equals('[orders]'));
      });

      test('wraps table.column in double brackets', () {
        expect(
          IdentifierValidator.escape('orders.order_id'),
          equals('[orders].[order_id]'),
        );
      });

      test('preserves wildcard table.*', () {
        expect(
          IdentifierValidator.escape('orders.*'),
          equals('[orders].*'),
        );
      });

      test('preserves bare wildcard *', () {
        expect(IdentifierValidator.escape('*'), equals('*'));
      });
    });

    group('validateAndEscape()', () {
      test('validates then escapes', () {
        expect(
          IdentifierValidator.validateAndEscape('orders'),
          equals('[orders]'),
        );
      });

      test('throws on invalid identifier', () {
        expect(
          () => IdentifierValidator.validateAndEscape('bad id'),
          throwsA(isA<QueryBuildError>()),
        );
      });
    });

    group('isSafe()', () {
      test('returns true for safe identifier', () {
        expect(IdentifierValidator.isSafe('orders'), isTrue);
        expect(IdentifierValidator.isSafe('order_items'), isTrue);
      });

      test('returns false for unsafe identifier', () {
        expect(IdentifierValidator.isSafe(''), isFalse);
        expect(IdentifierValidator.isSafe('a b'), isFalse);
        expect(IdentifierValidator.isSafe('1start'), isFalse);
      });
    });

    group('validateColumnRef()', () {
      test('validates bare column against allowed columns', () {
        expect(
          () => IdentifierValidator.validateColumnRef(
            'status',
            allowedColumns: {'id', 'status', 'total'},
          ),
          returnsNormally,
        );
      });

      test('throws for unknown bare column', () {
        expect(
          () => IdentifierValidator.validateColumnRef(
            'unknown',
            allowedColumns: {'id', 'status'},
          ),
          throwsA(isA<QueryBuildError>()),
        );
      });

      test('validates table.column with allowedTables', () {
        expect(
          () => IdentifierValidator.validateColumnRef(
            'orders.status',
            allowedTables: {'orders', 'customers'},
          ),
          returnsNormally,
        );
      });
    });
  });
}
