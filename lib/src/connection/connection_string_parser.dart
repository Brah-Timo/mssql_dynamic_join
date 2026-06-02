import '../exceptions/connection_error.dart';

/// Parses a semicolon-delimited ADO.NET-style SQL Server connection string
/// into a typed [ConnectionParams] record.
///
/// ### Supported keys (case-insensitive)
///
/// | Key              | Aliases                              | Required |
/// |------------------|--------------------------------------|----------|
/// | `Server`         | `Data Source`, `Host`, `Address`     | ✅       |
/// | `Database`       | `Initial Catalog`                    | ✅       |
/// | `User`           | `User ID`, `UID`, `Username`         | ✅       |
/// | `Password`       | `Pwd`, `PWD`                         | ✅       |
/// | `Port`           | —                                    | ❌ (1433)|
///
/// ### Example
///
/// ```dart
/// final params = ConnectionStringParser.parse(
///   'Server=192.168.1.100;Port=1433;Database=SalesDB;User=sa;Password=P@ss',
/// );
/// print(params.server);   // '192.168.1.100'
/// print(params.port);     // 1433
/// print(params.database); // 'SalesDB'
/// ```
final class ConnectionStringParser {
  // Prevent instantiation
  ConnectionStringParser._();

  /// Parses [connectionString] and returns a [ConnectionParams] record.
  ///
  /// Throws [ConnectionError] when a required field is missing.
  static ConnectionParams parse(String connectionString) {
    if (connectionString.trim().isEmpty) {
      throw const ConnectionError('Connection string must not be empty.');
    }

    final raw = _tokenize(connectionString);

    final server = _require(raw, const [
      'server',
      'data source',
      'host',
      'address',
      'addr',
    ], 'Server');

    final database = _require(raw, const [
      'database',
      'initial catalog',
    ], 'Database');

    final user = _require(raw, const [
      'user',
      'user id',
      'uid',
      'username',
    ], 'User');

    final password = _require(raw, const [
      'password',
      'pwd',
    ], 'Password');

    final portStr = _find(raw, const ['port']);
    final port = portStr != null ? int.tryParse(portStr) ?? 1433 : 1433;

    // Optional: encrypt / trust server certificate
    final encrypt = _find(raw, const ['encrypt'])?.toLowerCase() == 'true';
    final trustCert =
        _find(raw, const ['trustservercertificate'])?.toLowerCase() == 'true';

    return ConnectionParams(
      server: server,
      port: port,
      database: database,
      user: user,
      password: password,
      encrypt: encrypt,
      trustServerCertificate: trustCert,
    );
  }

  static Map<String, String> _tokenize(String cs) {
    final map = <String, String>{};
    for (final part in cs.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final idx = trimmed.indexOf('=');
      if (idx > 0) {
        final key = trimmed.substring(0, idx).trim().toLowerCase();
        final val = trimmed.substring(idx + 1).trim();
        map[key] = val;
      }
    }
    return map;
  }

  static String _require(
    Map<String, String> raw,
    List<String> keys,
    String fieldName,
  ) {
    final value = _find(raw, keys);
    if (value == null || value.isEmpty) {
      throw ConnectionError(
        'Missing required connection-string field "$fieldName". '
        'Expected one of: ${keys.map((k) => '"$k"').join(', ')}.',
      );
    }
    return value;
  }

  static String? _find(Map<String, String> raw, List<String> keys) {
    for (final key in keys) {
      if (raw.containsKey(key)) return raw[key];
    }
    return null;
  }
}

/// Typed parameters extracted from a connection string.
final class ConnectionParams {
  /// Hostname or IP address of the SQL Server instance.
  final String server;

  /// TCP port (default: 1433).
  final int port;

  /// Database (catalog) name.
  final String database;

  /// Login username.
  final String user;

  /// Login password.
  final String password;

  /// Whether TLS encryption is requested.
  final bool encrypt;

  /// Whether to trust the server's self-signed certificate.
  final bool trustServerCertificate;

  /// Creates a [ConnectionParams] record.
  const ConnectionParams({
    required this.server,
    required this.port,
    required this.database,
    required this.user,
    required this.password,
    this.encrypt = false,
    this.trustServerCertificate = false,
  });

  @override
  String toString() =>
      'ConnectionParams(server: $server:$port, database: $database, '
      'user: $user)';
}
