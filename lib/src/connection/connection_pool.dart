import 'dart:async';

import '../exceptions/connection_error.dart';
import '../exceptions/pool_exhausted_error.dart';
import 'mssql_driver_adapter.dart';

/// Manages a fixed pool of [MssqlDriverAdapter] connections.
///
/// ### Design
///
/// The pool eagerly opens [maxConnections] connections when [initialize] is
/// called and keeps them alive for the lifetime of the engine.  Each query
/// [acquire]s one connection, uses it, then [release]s it back — the
/// connection itself is never closed between queries.
///
/// ### Thread safety
///
/// Dart's single-threaded event loop means there are no true concurrent
/// mutations to the pool's internal state — `async` / `await` boundaries
/// are the only "preemption" points.  The pool is therefore safe to use
/// from multiple `async` callers without additional locking.
///
/// ### Exhaustion handling
///
/// When all connections are busy, [acquire] polls every
/// [_pollInterval] until a connection is freed or [acquireTimeout]
/// elapses.  On timeout, [PoolExhaustedError] is thrown.
final class ConnectionPool {
  final String _connectionString;
  final int maxConnections;
  final Duration connectionTimeout;

  /// How long [acquire] waits before throwing [PoolExhaustedError].
  ///
  /// Defaults to 30 seconds.
  final Duration acquireTimeout;

  /// Internal poll interval while waiting for an available connection.
  static const _pollInterval = Duration(milliseconds: 50);

  final List<MssqlDriverAdapter> _all = [];
  final List<MssqlDriverAdapter> _available = [];

  bool _initialized = false;
  bool _disposed = false;

  /// The factory that creates each adapter instance.
  ///
  /// Injecting the factory instead of a concrete class allows tests to
  /// substitute [MockDriverAdapter] without touching engine code.
  final MssqlDriverAdapter Function() _adapterFactory;

  /// Creates a [ConnectionPool].
  ///
  /// - [connectionString] — passed verbatim to each adapter's [connect].
  /// - [maxConnections]   — number of adapters to open (default: 5).
  /// - [adapterFactory]   — factory that produces one [MssqlDriverAdapter]
  ///   per slot.
  /// - [connectionTimeout] — per-connection open timeout.
  /// - [acquireTimeout]   — max wait in [acquire] before exhaustion error.
  ConnectionPool({
    required String connectionString,
    required MssqlDriverAdapter Function() adapterFactory,
    this.maxConnections = 5,
    this.connectionTimeout = const Duration(seconds: 15),
    this.acquireTimeout = const Duration(seconds: 30),
  })  : _connectionString = connectionString,
        _adapterFactory = adapterFactory;

  // ─────────────────────────────────────────────────────────────────────
  // Lifecycle
  // ─────────────────────────────────────────────────────────────────────

  /// Opens all connections and prepares the pool for use.
  ///
  /// Safe to call multiple times — subsequent calls are no-ops.
  ///
  /// Throws [ConnectionError] if any connection fails to open.
  Future<void> initialize() async {
    if (_initialized) return;

    for (var i = 0; i < maxConnections; i++) {
      final adapter = _adapterFactory();
      await adapter.connect(
        _connectionString,
        timeout: connectionTimeout,
      );
      _all.add(adapter);
      _available.add(adapter);
    }

    _initialized = true;
  }

  /// Closes all connections and marks the pool as disposed.
  ///
  /// After [dispose], the pool cannot be reused.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;

    for (final adapter in _all) {
      try {
        await adapter.disconnect();
      } catch (_) {
        // Best-effort: ignore errors during shutdown
      }
    }

    _all.clear();
    _available.clear();
  }

  // ─────────────────────────────────────────────────────────────────────
  // Acquire / Release
  // ─────────────────────────────────────────────────────────────────────

  /// Acquires an available connection from the pool.
  ///
  /// If no connection is currently free, polls every [_pollInterval] until
  /// one becomes available or [acquireTimeout] elapses.
  ///
  /// Throws:
  /// - [StateError] — if the pool is not initialized or already disposed.
  /// - [PoolExhaustedError] — if [acquireTimeout] elapses.
  Future<MssqlDriverAdapter> acquire() async {
    _assertReady();

    final deadline = DateTime.now().add(acquireTimeout);

    while (_available.isEmpty) {
      if (DateTime.now().isAfter(deadline)) {
        throw PoolExhaustedError(
          message:
              'All $maxConnections connections are busy. '
              'Increase EngineConfig.poolSize or reduce query concurrency.',
          waitedFor: acquireTimeout,
          poolSize: maxConnections,
        );
      }
      await Future<void>.delayed(_pollInterval);
    }

    return _available.removeLast();
  }

  /// Returns [adapter] to the available pool after a query completes.
  ///
  /// Safe to call even after [dispose] (silently ignored).
  void release(MssqlDriverAdapter adapter) {
    if (_disposed) return;
    if (!_available.contains(adapter)) {
      _available.add(adapter);
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // Convenience: execute with automatic acquire/release
  // ─────────────────────────────────────────────────────────────────────

  /// Acquires a connection, runs [callback], then releases the connection
  /// — even if [callback] throws.
  ///
  /// Returns whatever [callback] returns.
  Future<T> withConnection<T>(
    Future<T> Function(MssqlDriverAdapter adapter) callback,
  ) async {
    final adapter = await acquire();
    try {
      return await callback(adapter);
    } finally {
      release(adapter);
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // Status
  // ─────────────────────────────────────────────────────────────────────

  /// Number of connections currently available (not in use).
  int get availableCount => _available.length;

  /// Number of connections currently in use.
  int get inUseCount => _all.length - _available.length;

  /// `true` after [initialize] has completed successfully.
  bool get isInitialized => _initialized;

  /// `true` after [dispose] has been called.
  bool get isDisposed => _disposed;

  void _assertReady() {
    if (!_initialized) {
      throw StateError(
        'ConnectionPool has not been initialized. '
        'Call ConnectionPool.initialize() first.',
      );
    }
    if (_disposed) {
      throw StateError(
        'ConnectionPool has been disposed and cannot be reused.',
      );
    }
  }
}
