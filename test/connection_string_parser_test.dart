import 'package:mssql_dynamic_join/src/connection/connection_string_parser.dart';
import 'package:mssql_dynamic_join/src/exceptions/connection_error.dart';
import 'package:test/test.dart';

void main() {
  group('ConnectionStringParser', () {
    // ── Happy path ───────────────────────────────────────────────────
    test('parses standard connection string', () {
      final p = ConnectionStringParser.parse(
        'Server=192.168.1.100;Database=SalesDB;User=sa;Password=P@ss!',
      );
      expect(p.server, equals('192.168.1.100'));
      expect(p.database, equals('SalesDB'));
      expect(p.user, equals('sa'));
      expect(p.password, equals('P@ss!'));
      expect(p.port, equals(1433)); // default
    });

    test('parses explicit Port', () {
      final p = ConnectionStringParser.parse(
        'Server=10.0.0.1;Port=14330;Database=DB;User=sa;Password=x',
      );
      expect(p.port, equals(14330));
    });

    test('accepts "User ID" alias for user', () {
      final p = ConnectionStringParser.parse(
        'Server=10.0.0.1;Database=DB;User ID=admin;Password=x',
      );
      expect(p.user, equals('admin'));
    });

    test('accepts "Initial Catalog" alias for database', () {
      final p = ConnectionStringParser.parse(
        'Server=10.0.0.1;Initial Catalog=MyDB;User=sa;Password=x',
      );
      expect(p.database, equals('MyDB'));
    });

    test('is case-insensitive for key names', () {
      final p = ConnectionStringParser.parse(
        'SERVER=10.0.0.1;DATABASE=DB;USER=sa;PASSWORD=x',
      );
      expect(p.server, equals('10.0.0.1'));
      expect(p.database, equals('DB'));
    });

    test('parses TrustServerCertificate=true', () {
      final p = ConnectionStringParser.parse(
        'Server=10.0.0.1;Database=DB;User=sa;Password=x;'
        'TrustServerCertificate=true',
      );
      expect(p.trustServerCertificate, isTrue);
    });

    // ── Error cases ──────────────────────────────────────────────────
    test('throws ConnectionError for empty string', () {
      expect(
        () => ConnectionStringParser.parse(''),
        throwsA(isA<ConnectionError>()),
      );
    });

    test('throws ConnectionError when Server is missing', () {
      expect(
        () => ConnectionStringParser.parse(
          'Database=DB;User=sa;Password=x',
        ),
        throwsA(isA<ConnectionError>()),
      );
    });

    test('throws ConnectionError when Database is missing', () {
      expect(
        () => ConnectionStringParser.parse(
          'Server=10.0.0.1;User=sa;Password=x',
        ),
        throwsA(isA<ConnectionError>()),
      );
    });

    test('throws ConnectionError when User is missing', () {
      expect(
        () => ConnectionStringParser.parse(
          'Server=10.0.0.1;Database=DB;Password=x',
        ),
        throwsA(isA<ConnectionError>()),
      );
    });

    // ── toString ─────────────────────────────────────────────────────
    test('ConnectionParams.toString() does not expose password', () {
      final p = ConnectionStringParser.parse(
        'Server=10.0.0.1;Database=DB;User=sa;Password=supersecret',
      );
      expect(p.toString(), isNot(contains('supersecret')));
    });
  });
}
