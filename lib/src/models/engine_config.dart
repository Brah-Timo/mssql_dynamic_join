import 'package:meta/meta.dart';

import 'relation.dart';

/// Configuration bundle passed to [MSSQLJoinEngine] at construction time.
///
/// Separating configuration from the engine class makes it easy to:
/// - Swap configs in tests without rebuilding engine logic.
/// - Serialize / deserialize connection settings.
/// - Validate settings in one place before the engine boots.
///
/// ### Minimal example
///
/// ```dart
/// final config = EngineConfig(
///   connectionString:
///       'Server=192.168.1.100;Database=SalesDB;User=sa;Password=P@ssw0rd!',
///   relations: {
///     'orders': {
///       'customer': Relation('customers', 'customer_id', 'id'),
///     },
///   },
/// );
/// ```
///
/// ### Enterprise example with all options
///
/// ```dart
/// final config = EngineConfig(
///   connectionString: '…',
///   relations: { … },
///   poolSize: 20,
///   joinPathCacheSize: 2000,
///   autoReverseRelations: true,
///   debugSql: false,
/// );
/// ```
@immutable
final class EngineConfig {
  /// MSSQL connection string in ADO.NET / JDBC-style semicolon format.
  ///
  /// Expected keys (case-insensitive):
  /// - `Server`   — IP address or hostname (required)
  /// - `Port`     — TCP port (default: `1433`)
  /// - `Database` — database name (required)
  /// - `User`     — login name (required)
  /// - `Password` — login password (required)
  ///
  /// Example:
  /// ```
  /// Server=192.168.1.100;Port=1433;Database=SalesDB;User=sa;Password=P@ssw0rd!
  /// ```
  final String connectionString;

  /// The full relations map consumed by [JoinGraph].
  ///
  /// Structure: `sourceTable → { logicalAlias → Relation }`.
  final Map<String, Map<String, Relation>> relations;

  /// Maximum number of concurrent database connections to maintain.
  ///
  /// Defaults to `5`.
  final int poolSize;

  /// Timeout for establishing each individual connection.
  ///
  /// Defaults to `Duration(seconds: 15)`.
  final Duration connectionTimeout;

  /// When `true`, every executed SQL statement and its bound parameters are
  /// printed to `stdout`.
  ///
  /// Defaults to `false`.
  final bool debugSql;

  /// Maximum number of JOIN paths to keep in the LRU cache.
  ///
  /// Set to `0` to disable caching entirely.
  ///
  /// Defaults to `1000`.
  final int joinPathCacheSize;

  /// When `true` (the default), every declared relation `A → B` automatically
  /// generates a reverse relation `B → A`.
  ///
  /// This allows the resolver to find paths in both directions without the
  /// user declaring symmetric relations explicitly.
  ///
  /// Defaults to `true`.
  final bool autoReverseRelations;

  /// Creates an [EngineConfig].
  const EngineConfig({
    required this.connectionString,
    required this.relations,
    this.poolSize = 5,
    this.connectionTimeout = const Duration(seconds: 15),
    this.debugSql = false,
    this.joinPathCacheSize = 1000,
    this.autoReverseRelations = true,
  });

  /// Validates the config and throws [ArgumentError] on failure.
  ///
  /// Called automatically by [MSSQLJoinEngine] at construction time;
  /// you may also call it manually in your own tests.
  void validate() {
    if (connectionString.trim().isEmpty) {
      throw ArgumentError.value(
        connectionString,
        'connectionString',
        'Connection string must not be empty.',
      );
    }
    if (relations.isEmpty) {
      throw ArgumentError.value(
        relations,
        'relations',
        'At least one table relation must be defined.',
      );
    }
    if (poolSize < 1) {
      throw ArgumentError.value(
        poolSize,
        'poolSize',
        'poolSize must be >= 1.',
      );
    }
    if (joinPathCacheSize < 0) {
      throw ArgumentError.value(
        joinPathCacheSize,
        'joinPathCacheSize',
        'joinPathCacheSize must be >= 0 (0 = disabled).',
      );
    }
  }

  @override
  String toString() =>
      'EngineConfig(pool: $poolSize, tables: ${relations.keys.toList()}, '
      'cache: $joinPathCacheSize, autoReverse: $autoReverseRelations)';
}
