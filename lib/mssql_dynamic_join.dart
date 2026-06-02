/// # mssql_dynamic_join
///
/// A dynamic SQL JOIN engine for Microsoft SQL Server in Dart/Flutter.
///
/// Define your table relations once, and the engine automatically:
/// - Discovers JOIN paths via BFS graph traversal.
/// - Generates fully-parameterized T-SQL `SELECT` statements.
/// - Executes queries through a managed connection pool.
///
/// ## Quick start
///
/// ```dart
/// import 'package:mssql_dynamic_join/mssql_dynamic_join.dart';
///
/// final db = MSSQLJoinEngine.create(
///   connectionString:
///       'Server=192.168.1.100;Database=SalesDB;User=sa;Password=P@ssw0rd!',
///   relations: {
///     'orders': {
///       'customer': Relation('customers', 'customer_id', 'id'),
///       'items':    Relation('order_items', 'order_id', 'order_id'),
///     },
///     'order_items': {
///       'product': Relation('products', 'product_id', 'id'),
///     },
///   },
/// );
///
/// await db.initialize();
///
/// final rows = await db.query(
///   select: [
///     'customers.city',
///     'products.name',
///     'SUM(order_items.qty * order_items.price) as revenue',
///   ],
///   from: 'orders',
///   where: {
///     'orders.order_date': between(DateTime(2026,4,1), DateTime(2026,4,30)),
///   },
///   groupBy: ['customers.city', 'products.name'],
///   orderBy: ['revenue DESC'],
/// );
///
/// await db.dispose();
/// ```
library mssql_dynamic_join;

// ─── Engine ──────────────────────────────────────────────────────────────────

/// The primary API — create, initialize, and query through this class.
export 'src/engine/mssql_join_engine.dart';

// ─── Configuration & Models ──────────────────────────────────────────────────

/// Engine configuration bundle (connection string + relations + pool settings).
export 'src/models/engine_config.dart';

/// Relation descriptor between two tables.
export 'src/models/relation.dart';

/// JOIN type enum (inner / left / right / fullOuter).
export 'src/models/join_type.dart';

/// Query options bag (mirrors all SQL clauses).
export 'src/models/query_options.dart';

/// Rich query result with rows + metadata.
export 'src/models/query_result.dart';

// ─── Condition helpers ────────────────────────────────────────────────────────

/// All condition types and factory functions:
/// [between], [like], [notLike], [gt], [lt], [gte], [lte], [neq], [notNull].
export 'src/helpers/conditions.dart';

// ─── Connection adapter interface ────────────────────────────────────────────

/// Abstract adapter interface for custom driver integrations.
export 'src/connection/mssql_driver_adapter.dart';

/// Transaction-capable adapter interface.
export 'src/connection/transaction_adapter.dart';

/// Reference adapter implementation (wraps package:mssql_connection).
export 'src/connection/mssql_connection_adapter.dart';

/// Connection-string parser utility.
export 'src/connection/connection_string_parser.dart';

// ─── Exceptions ──────────────────────────────────────────────────────────────

/// Thrown when no JOIN path exists between the root and a required table.
export 'src/exceptions/join_resolution_error.dart';

/// Thrown when multiple equal-priority JOIN paths exist (ambiguous path).
export 'src/exceptions/ambiguous_join_path_error.dart';

/// Thrown when the database connection fails.
export 'src/exceptions/connection_error.dart';

/// Thrown when SQL cannot be built from the given options.
export 'src/exceptions/query_build_error.dart';

/// Thrown when the connection pool is exhausted.
export 'src/exceptions/pool_exhausted_error.dart';

// ─── Transactions ────────────────────────────────────────────────────────────

/// Transaction scope — used inside [MSSQLJoinEngine.transaction] callbacks.
export 'src/engine/transaction_scope.dart';

// ─── Result cache ─────────────────────────────────────────────────────────────

/// TTL + LRU result cache for complete query results.
export 'src/engine/query_result_cache.dart';

// ─── Resilience ──────────────────────────────────────────────────────────────

/// Retry policy with exponential back-off + jitter.
export 'src/resilience/retry_policy.dart';

/// Circuit breaker pattern for database operations.
export 'src/resilience/circuit_breaker.dart';

// ─── JOIN path cache ─────────────────────────────────────────────────────────

/// LRU JOIN path cache — inspect hit/miss statistics, clear, or invalidate.
export 'src/builder/join_path_cache.dart';

// ─── Query builder (fluent API) ──────────────────────────────────────────────

/// Fluent [QueryBuilder] and [QueryBuilderExtension.from] entry point.
export 'src/engine/query_builder.dart';

/// Pre-compiled query structure for high-throughput scenarios.
export 'src/engine/compiled_query.dart';

/// Rich per-query debug information (JOIN path, cache, timing).
export 'src/helpers/query_debug_info.dart';

// ─── Aggregate DSL ───────────────────────────────────────────────────────────

/// Aggregate function builders: [sum], [avg], [count], [min], [max], etc.
export 'src/helpers/aggregate.dart';

// ─── Schema Registry ─────────────────────────────────────────────────────────

/// Optional schema metadata layer for identifier validation.
export 'src/schema/schema_registry.dart';

// ─── Security ────────────────────────────────────────────────────────────────

/// SQL Server identifier validator and escaper.
export 'src/security/identifier_validator.dart';

// ─── Developer utilities ─────────────────────────────────────────────────────

/// SQL debug logger — override the print sink in tests.
export 'src/helpers/sql_logger.dart';
