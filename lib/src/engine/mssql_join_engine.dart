import '../builder/join_graph.dart';
import '../builder/join_path_cache.dart';
import '../builder/join_resolver.dart';
import '../connection/connection_pool.dart';
import '../connection/mssql_connection_adapter.dart';
import '../connection/mssql_driver_adapter.dart';
import '../connection/transaction_adapter.dart';
import '../helpers/sql_logger.dart';
import '../models/engine_config.dart';
import '../models/query_options.dart';
import '../models/query_result.dart';
import '../models/relation.dart';
import 'query_executor.dart';
import 'transaction_scope.dart';

/// The primary public API of `mssql_dynamic_join`.
///
/// [MSSQLJoinEngine] is a long-lived singleton that you create **once** at
/// app startup.  It:
///
/// 1. Builds a directed relation graph from the [EngineConfig.relations] map.
/// 2. Opens a [ConnectionPool] with [EngineConfig.poolSize] connections.
/// 3. Exposes [query], [first], [count], [rawQuery], and [previewSql]
///    methods that drive the full pipeline (BFS graph traversal → SQL
///    generation → parameterized execution → result mapping).
///
/// ### New features (v2)
///
/// - **Bidirectional relations** — declare `A → B` and the engine also
///   resolves `B → A` automatically (enabled by [EngineConfig.autoReverseRelations]).
/// - **JOIN path cache** — resolved paths are cached in an LRU store
///   (size configurable via [EngineConfig.joinPathCacheSize]).
/// - **Ambiguous path detection** — [AmbiguousJoinPathError] is thrown when
///   multiple equal-priority paths exist; use [Relation.priority] to resolve.
///
/// ---
///
/// ### Minimal setup
///
/// ```dart
/// final db = MSSQLJoinEngine(
///   config: EngineConfig(
///     connectionString:
///         'Server=192.168.1.100;Database=SalesDB;User=sa;Password=P@ssw0rd!',
///     relations: {
///       'orders': {
///         'customer': Relation('customers', 'customer_id', 'id'),
///         'items':    Relation('order_items', 'order_id', 'order_id'),
///       },
///       'order_items': {
///         'product': Relation('products', 'product_id', 'id'),
///       },
///     },
///   ),
/// );
/// await db.initialize();
/// ```
final class MSSQLJoinEngine {
  final EngineConfig _config;
  final MssqlDriverAdapter Function() _adapterFactory;

  late final JoinGraph _graph;
  late final JoinPathCache _cache;
  late final JoinResolver _resolver;
  late final ConnectionPool _pool;
  late final QueryExecutor _executor;

  /// Preview executor: no pool needed, initialized at construction so
  /// [previewSql] works before [initialize] is called.
  late final QueryExecutor _previewExecutor;

  bool _initialized = false;

  // ─────────────────────────────────────────────────────────────────────────
  // Constructor
  // ─────────────────────────────────────────────────────────────────────────

  /// Creates an [MSSQLJoinEngine].
  ///
  /// - [config]         — full engine configuration.
  /// - [adapterFactory] — factory that produces one [MssqlDriverAdapter]
  ///   per connection slot.  Defaults to [MssqlConnectionAdapter].
  ///
  /// **Does NOT open any connections** — call [initialize] to do that.
  MSSQLJoinEngine({
    required EngineConfig config,
    MssqlDriverAdapter Function()? adapterFactory,
  })  : _config = config,
        _adapterFactory = adapterFactory ?? MssqlConnectionAdapter.new {
    config.validate();

    // Build graph (cheap, in-memory)
    _graph = JoinGraph()..build(
      config.relations,
      autoReverseRelations: config.autoReverseRelations,
    );

    _cache = JoinPathCache(maxSize: config.joinPathCacheSize);
    _resolver = JoinResolver(_graph, cache: _cache);

    // Preview executor works without a real pool
    _previewExecutor = QueryExecutor(
      resolver: _resolver,
      pool: null,
      cache: _cache,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Convenience factory
  // ─────────────────────────────────────────────────────────────────────────

  /// Convenience constructor — accepts the connection string and relations
  /// map directly.
  ///
  /// ```dart
  /// final db = MSSQLJoinEngine.create(
  ///   connectionString: 'Server=…;Database=…;User=sa;Password=…',
  ///   relations: {
  ///     'orders': {'customer': Relation('customers','customer_id','id')},
  ///   },
  /// );
  /// await db.initialize();
  /// ```
  factory MSSQLJoinEngine.create({
    required String connectionString,
    required Map<String, Map<String, Relation>> relations,
    int poolSize = 5,
    Duration connectionTimeout = const Duration(seconds: 15),
    bool debugSql = false,
    int joinPathCacheSize = 1000,
    bool autoReverseRelations = true,
    MssqlDriverAdapter Function()? adapterFactory,
  }) {
    return MSSQLJoinEngine(
      config: EngineConfig(
        connectionString: connectionString,
        relations: relations,
        poolSize: poolSize,
        connectionTimeout: connectionTimeout,
        debugSql: debugSql,
        joinPathCacheSize: joinPathCacheSize,
        autoReverseRelations: autoReverseRelations,
      ),
      adapterFactory: adapterFactory,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Lifecycle
  // ─────────────────────────────────────────────────────────────────────────

  /// Opens all database connections in the pool.
  ///
  /// Must be called (and awaited) before any query method.
  /// Safe to call multiple times — subsequent calls are no-ops.
  Future<void> initialize() async {
    if (_initialized) return;

    _pool = ConnectionPool(
      connectionString: _config.connectionString,
      adapterFactory: _adapterFactory,
      maxConnections: _config.poolSize,
      connectionTimeout: _config.connectionTimeout,
    );

    await _pool.initialize();

    _executor = QueryExecutor(resolver: _resolver, pool: _pool, cache: _cache);
    _initialized = true;
  }

  /// Closes all database connections and releases resources.
  ///
  /// After [dispose], this instance cannot be reused.
  Future<void> dispose() async {
    if (!_initialized) return;
    await _pool.dispose();
    _initialized = false;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // PRIMARY QUERY API
  // ─────────────────────────────────────────────────────────────────────────

  /// Executes a dynamic SELECT query and returns all matching rows.
  ///
  /// The engine automatically:
  /// - Detects which tables are referenced in [select] / [where] / [groupBy]
  ///   / [having].
  /// - Resolves the shortest JOIN path via BFS on the relations graph.
  /// - Builds a fully parameterized T-SQL statement.
  /// - Executes it using a pooled connection.
  Future<List<Map<String, dynamic>>> query({
    required List<String> select,
    required String from,
    Map<String, dynamic>? where,
    List<String>? groupBy,
    List<String>? orderBy,
    Map<String, dynamic>? having,
    int? limit,
    int? offset,
    bool? debugSql,
  }) async {
    await _ensureInitialized();

    final options = QueryOptions(
      select: select,
      from: from,
      where: where,
      groupBy: groupBy,
      orderBy: orderBy,
      having: having,
      limit: limit,
      offset: offset,
      debugSql: debugSql ?? _config.debugSql,
    );

    final result = await _executor.execute(options);
    return result.rows;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Rich result variant
  // ─────────────────────────────────────────────────────────────────────────

  /// Same as [query] but returns a full [QueryResult] including execution
  /// time and the generated SQL.
  Future<QueryResult> queryResult({
    required List<String> select,
    required String from,
    Map<String, dynamic>? where,
    List<String>? groupBy,
    List<String>? orderBy,
    Map<String, dynamic>? having,
    int? limit,
    int? offset,
    bool? debugSql,
  }) async {
    await _ensureInitialized();

    final options = QueryOptions(
      select: select,
      from: from,
      where: where,
      groupBy: groupBy,
      orderBy: orderBy,
      having: having,
      limit: limit,
      offset: offset,
      debugSql: debugSql ?? _config.debugSql,
    );

    return _executor.execute(options);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Convenience helpers
  // ─────────────────────────────────────────────────────────────────────────

  /// Returns the **first** matching row, or `null` if no rows match.
  ///
  /// Internally applies `limit: 1`.
  Future<Map<String, dynamic>?> first({
    required List<String> select,
    required String from,
    Map<String, dynamic>? where,
    List<String>? orderBy,
    bool? debugSql,
  }) async {
    final rows = await query(
      select: select,
      from: from,
      where: where,
      orderBy: orderBy,
      limit: 1,
      debugSql: debugSql,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Returns the number of rows matching the optional [where] conditions.
  Future<int> count({
    required String from,
    Map<String, dynamic>? where,
    bool? debugSql,
  }) async {
    final rows = await query(
      select: ['COUNT(*) AS _cnt'],
      from: from,
      where: where,
      debugSql: debugSql,
    );
    if (rows.isEmpty) return 0;
    final value = rows.first['_cnt'];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  /// Returns `true` when at least one row matches the conditions.
  Future<bool> exists({
    required String from,
    required Map<String, dynamic> where,
    bool? debugSql,
  }) async {
    final n = await count(from: from, where: where, debugSql: debugSql);
    return n > 0;
  }

  /// Fetches a paginated page of rows.
  ///
  /// - [page]     — 1-based page number.
  /// - [pageSize] — number of rows per page.
  Future<List<Map<String, dynamic>>> paginate({
    required List<String> select,
    required String from,
    required List<String> orderBy,
    Map<String, dynamic>? where,
    int page = 1,
    int pageSize = 25,
    bool? debugSql,
  }) async {
    if (page < 1) throw ArgumentError.value(page, 'page', 'Must be >= 1');
    if (pageSize < 1) {
      throw ArgumentError.value(pageSize, 'pageSize', 'Must be >= 1');
    }

    return query(
      select: select,
      from: from,
      where: where,
      orderBy: orderBy,
      limit: pageSize,
      offset: (page - 1) * pageSize,
      debugSql: debugSql,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Transactions
  // ─────────────────────────────────────────────────────────────────────────

  /// Executes [callback] inside a database transaction.
  ///
  /// The engine acquires one connection from the pool, begins a transaction,
  /// runs [callback], then commits on success or rolls back on failure.
  ///
  /// Requires the underlying adapter to implement [TransactionAdapter].
  /// Throws [TransactionNotSupportedError] when the adapter does not support
  /// transactions.
  ///
  /// ```dart
  /// await db.transaction((scope) async {
  ///   await scope.executeNonQuery(
  ///     'INSERT INTO orders (customer_id, total) VALUES (@cid, @total)',
  ///     {'@cid': customerId, '@total': amount},
  ///   );
  ///   await scope.executeNonQuery(
  ///     'UPDATE customers SET balance = balance - @total WHERE id = @cid',
  ///     {'@cid': customerId, '@total': amount},
  ///   );
  /// });
  /// ```
  Future<T> transaction<T>(
    Future<T> Function(TransactionScope scope) callback,
  ) async {
    await _ensureInitialized();

    final adapter = await _pool.acquire();
    try {
      if (adapter is! TransactionAdapter) {
        _pool.release(adapter);
        throw TransactionNotSupportedError();
      }
      final result = await TransactionScope.run(adapter, callback);
      return result;
    } finally {
      _pool.release(adapter);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Raw SQL
  // ─────────────────────────────────────────────────────────────────────────

  /// Executes a hand-written SQL statement.
  ///
  /// ⚠️ SQL injection responsibility shifts entirely to the caller.
  /// Always use named parameters.
  Future<List<Map<String, dynamic>>> rawQuery(
    String sql, [
    Map<String, dynamic> params = const {},
  ]) async {
    await _ensureInitialized();

    if (_config.debugSql) {
      SqlLogger.logQuery(sql: sql, params: params);
    }

    return _pool.withConnection((adapter) => adapter.execute(sql, params));
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SQL preview
  // ─────────────────────────────────────────────────────────────────────────

  /// Returns the SQL that would be generated for the given parameters
  /// **without** executing it or touching the database.
  ///
  /// Safe to call **before** [initialize].
  ///
  /// ```dart
  /// final sql = db.previewSql(
  ///   select: ['customers.city', 'COUNT(*) AS cnt'],
  ///   from: 'orders',
  ///   groupBy: ['customers.city'],
  /// );
  /// print(sql);
  /// ```
  String previewSql({
    required List<String> select,
    required String from,
    Map<String, dynamic>? where,
    List<String>? groupBy,
    List<String>? orderBy,
    Map<String, dynamic>? having,
    int? limit,
    int? offset,
  }) {
    final options = QueryOptions(
      select: select,
      from: from,
      where: where,
      groupBy: groupBy,
      orderBy: orderBy,
      having: having,
      limit: limit,
      offset: offset,
    );

    return _previewExecutor.preview(options);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Status / introspection
  // ─────────────────────────────────────────────────────────────────────────

  /// `true` after [initialize] has completed successfully.
  bool get isInitialized => _initialized;

  /// Number of connections currently available in the pool.
  int get availableConnections => _initialized ? _pool.availableCount : 0;

  /// Number of connections currently executing queries.
  int get busyConnections => _initialized ? _pool.inUseCount : 0;

  /// All table names registered in the relation graph (including auto-reverse).
  Set<String> get registeredTables => _graph.allTables;

  /// The underlying [EngineConfig] (read-only).
  EngineConfig get config => _config;

  /// The JOIN path cache — useful for cache statistics and manual
  /// invalidation after schema changes.
  JoinPathCache get joinPathCache => _cache;

  // ─────────────────────────────────────────────────────────────────────────
  // Private helpers
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _ensureInitialized() async {
    if (!_initialized) {
      await initialize();
    }
  }
}
