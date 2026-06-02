/// Thrown by [ConnectionPool.acquire] when all connections are in use and
/// the pool's configured wait timeout elapses before one becomes free.
///
/// **Resolution**:
/// - Increase [EngineConfig.poolSize] to allow more parallel connections.
/// - Reduce concurrency in your query layer (e.g. use sequential `await`
///   instead of `Future.wait` with a large list).
/// - Profile long-running queries and optimise them so connections are
///   released faster.
final class PoolExhaustedError implements Exception {
  /// Human-readable message.
  final String message;

  /// How long the pool waited before giving up.
  final Duration waitedFor;

  /// The configured maximum pool size at the time of failure.
  final int poolSize;

  /// Creates a [PoolExhaustedError].
  const PoolExhaustedError({
    required this.message,
    required this.waitedFor,
    required this.poolSize,
  });

  @override
  String toString() =>
      'PoolExhaustedError: $message '
      '(waited ${waitedFor.inMilliseconds}ms, pool size: $poolSize)';
}
