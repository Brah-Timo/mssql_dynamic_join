import '../exceptions/connection_error.dart';

/// Circuit breaker states.
enum CircuitState {
  /// Circuit is closed (normal operation — requests flow through).
  closed,

  /// Circuit is open (failures exceeded threshold — requests fail-fast).
  open,

  /// Circuit is half-open (testing if the service has recovered).
  halfOpen,
}

/// Implements the **Circuit Breaker** pattern for database operations.
///
/// The circuit breaker prevents cascading failures when the database is
/// unavailable by short-circuiting requests after a threshold of consecutive
/// failures.
///
/// ### State machine
///
/// ```
/// CLOSED ──(failures >= threshold)──► OPEN
///   ▲                                    │
///   │                      (resetTimeout elapses)
///   │                                    ▼
///   └──(probe succeeds)──── HALF-OPEN ◄──┘
///                              │
///                     (probe fails)
///                              ▼
///                           OPEN
/// ```
///
/// ### Usage
///
/// ```dart
/// final breaker = CircuitBreaker(
///   failureThreshold: 5,
///   resetTimeout: Duration(seconds: 30),
///   halfOpenProbeCount: 2,
/// );
///
/// final rows = await breaker.execute(() => adapter.execute(sql, params));
/// ```
final class CircuitBreaker {
  /// Number of consecutive failures before the circuit opens.
  final int failureThreshold;

  /// Duration to wait in OPEN state before transitioning to HALF-OPEN.
  final Duration resetTimeout;

  /// Number of consecutive successes in HALF-OPEN required to close the circuit.
  final int halfOpenProbeCount;

  CircuitState _state = CircuitState.closed;
  int _consecutiveFailures = 0;
  int _halfOpenSuccesses = 0;
  DateTime? _openedAt;

  /// Creates a [CircuitBreaker].
  CircuitBreaker({
    this.failureThreshold = 5,
    this.resetTimeout = const Duration(seconds: 30),
    this.halfOpenProbeCount = 2,
  });

  // ──────────────────────────────────────────────────────────────────────────
  // State
  // ──────────────────────────────────────────────────────────────────────────

  /// Current state of the circuit breaker.
  CircuitState get state => _state;

  /// `true` when the circuit is open (requests will fail-fast).
  bool get isOpen => _state == CircuitState.open;

  /// `true` when the circuit is closed (normal operation).
  bool get isClosed => _state == CircuitState.closed;

  /// Number of consecutive failures recorded since last reset.
  int get consecutiveFailures => _consecutiveFailures;

  // ──────────────────────────────────────────────────────────────────────────
  // Execution
  // ──────────────────────────────────────────────────────────────────────────

  /// Executes [operation] respecting the circuit breaker state.
  ///
  /// - **CLOSED** — executes normally; records failures.
  /// - **OPEN**   — throws [CircuitOpenError] immediately (fail-fast).
  /// - **HALF-OPEN** — executes as a probe; close on success, re-open on failure.
  Future<T> execute<T>(Future<T> Function() operation) async {
    _maybeTransitionFromOpen();

    if (_state == CircuitState.open) {
      throw CircuitOpenError(
        openedAt: _openedAt!,
        resetTimeout: resetTimeout,
        failureThreshold: failureThreshold,
      );
    }

    try {
      final result = await operation();
      _onSuccess();
      return result;
    } catch (e) {
      _onFailure();
      rethrow;
    }
  }

  /// Manually resets the circuit breaker to CLOSED state.
  void reset() {
    _state = CircuitState.closed;
    _consecutiveFailures = 0;
    _halfOpenSuccesses = 0;
    _openedAt = null;
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Internal transitions
  // ──────────────────────────────────────────────────────────────────────────

  void _onSuccess() {
    if (_state == CircuitState.halfOpen) {
      _halfOpenSuccesses++;
      if (_halfOpenSuccesses >= halfOpenProbeCount) {
        // Enough probes succeeded — close the circuit
        _state = CircuitState.closed;
        _consecutiveFailures = 0;
        _halfOpenSuccesses = 0;
        _openedAt = null;
      }
    } else {
      // CLOSED state: reset failure counter
      _consecutiveFailures = 0;
    }
  }

  void _onFailure() {
    if (_state == CircuitState.halfOpen) {
      // Probe failed — re-open the circuit
      _state = CircuitState.open;
      _openedAt = DateTime.now();
      _halfOpenSuccesses = 0;
    } else {
      _consecutiveFailures++;
      if (_consecutiveFailures >= failureThreshold) {
        _state = CircuitState.open;
        _openedAt = DateTime.now();
      }
    }
  }

  void _maybeTransitionFromOpen() {
    if (_state != CircuitState.open) return;

    final openedAt = _openedAt;
    if (openedAt == null) return;

    if (DateTime.now().difference(openedAt) >= resetTimeout) {
      _state = CircuitState.halfOpen;
      _halfOpenSuccesses = 0;
    }
  }
}

// ─── Exception ────────────────────────────────────────────────────────────────

/// Thrown when [CircuitBreaker.execute] is called while the circuit is open.
final class CircuitOpenError extends ConnectionError {
  /// When the circuit was opened.
  final DateTime openedAt;

  /// Duration before the circuit transitions to HALF-OPEN.
  final Duration resetTimeout;

  /// Failure threshold that triggered the circuit to open.
  final int failureThreshold;

  /// Creates a [CircuitOpenError].
  CircuitOpenError({
    required this.openedAt,
    required this.resetTimeout,
    required this.failureThreshold,
  }) : super(
          'Circuit breaker is OPEN — database is considered unavailable. '
          'Opened at $openedAt after $failureThreshold consecutive failures. '
          'Will probe again after ${resetTimeout.inSeconds}s.',
        );
}
