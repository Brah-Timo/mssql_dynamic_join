/// Configures automatic retry behaviour for failed database operations.
///
/// [RetryPolicy] works in conjunction with [ConnectionPool.withRetry] and
/// implements **exponential back-off with jitter** to avoid thundering-herd
/// problems under load.
///
/// ### Example
///
/// ```dart
/// final db = MSSQLJoinEngine(
///   config: EngineConfig(
///     connectionString: '…',
///     relations: { … },
///     retryPolicy: RetryPolicy(
///       maxAttempts: 3,
///       baseDelay: Duration(milliseconds: 200),
///       maxDelay: Duration(seconds: 5),
///       retryOn: {ConnectionError, PoolExhaustedError},
///     ),
///   ),
/// );
/// ```
final class RetryPolicy {
  /// Maximum number of attempts (including the first one).
  ///
  /// `1` means no retries.  Defaults to `3`.
  final int maxAttempts;

  /// Base delay between retries before back-off.
  ///
  /// The actual delay is `min(baseDelay * 2^attempt, maxDelay)` plus random
  /// jitter (up to 20 % of the computed delay).
  ///
  /// Defaults to `200 ms`.
  final Duration baseDelay;

  /// Hard cap on the delay between retries.
  ///
  /// Defaults to `5 s`.
  final Duration maxDelay;

  /// Exception types that should trigger a retry.
  ///
  /// When empty (the default), all exceptions are retried up to [maxAttempts].
  final Set<Type> retryOn;

  /// When `true`, the last caught exception is rethrown when all attempts
  /// are exhausted.  Defaults to `true`.
  final bool rethrowOnExhaustion;

  /// Creates a [RetryPolicy].
  const RetryPolicy({
    this.maxAttempts = 3,
    this.baseDelay = const Duration(milliseconds: 200),
    this.maxDelay = const Duration(seconds: 5),
    this.retryOn = const {},
    this.rethrowOnExhaustion = true,
  });

  /// A policy that disables retries entirely.
  static const noRetry = RetryPolicy(maxAttempts: 1);

  // ──────────────────────────────────────────────────────────────────────────
  // Execution helper
  // ──────────────────────────────────────────────────────────────────────────

  /// Executes [operation], retrying according to this policy.
  ///
  /// Returns the result of the first successful attempt, or throws the last
  /// exception when all attempts fail and [rethrowOnExhaustion] is `true`.
  Future<T> execute<T>(Future<T> Function() operation) async {
    Object? lastError;
    StackTrace? lastStack;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        return await operation();
      } catch (e, st) {
        lastError = e;
        lastStack = st;

        // Check if this exception type should be retried
        if (retryOn.isNotEmpty &&
            !retryOn.any((type) => e.runtimeType == type)) {
          // Non-retryable exception — fail immediately
          if (rethrowOnExhaustion) rethrow;
          return Future.error(e, st);
        }

        if (attempt + 1 >= maxAttempts) break;

        // Compute exponential back-off with jitter
        final delay = _computeDelay(attempt);
        await Future<void>.delayed(delay);
      }
    }

    if (rethrowOnExhaustion && lastError != null) {
      Error.throwWithStackTrace(lastError, lastStack ?? StackTrace.empty);
    }

    // This branch is unreachable when rethrowOnExhaustion is true
    throw StateError('RetryPolicy exhausted without error and without result.');
  }

  /// Computes the delay for attempt [n] (0-indexed) with exponential back-off
  /// and up to 20 % random jitter.
  Duration _computeDelay(int n) {
    final base = baseDelay.inMilliseconds;
    final exp = base * (1 << n); // base * 2^n
    final capped = exp.clamp(base, maxDelay.inMilliseconds);

    // Add jitter: [0, 20%) of the computed delay using microsecond seed
    final seed = DateTime.now().microsecondsSinceEpoch % 100;
    final jitterMs = ((capped * 0.2) * seed / 100).round();
    return Duration(milliseconds: capped + jitterMs);
  }

  @override
  String toString() =>
      'RetryPolicy(maxAttempts: $maxAttempts, baseDelay: ${baseDelay.inMilliseconds}ms, '
      'maxDelay: ${maxDelay.inSeconds}s)';
}
