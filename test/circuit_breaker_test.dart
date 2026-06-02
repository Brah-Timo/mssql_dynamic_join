import 'package:mssql_dynamic_join/src/resilience/circuit_breaker.dart';
import 'package:test/test.dart';

void main() {
  group('CircuitBreaker', () {
    test('is CLOSED by default', () {
      final cb = CircuitBreaker(failureThreshold: 3);
      expect(cb.state, equals(CircuitState.closed));
      expect(cb.isClosed, isTrue);
      expect(cb.isOpen, isFalse);
    });

    test('transitions to OPEN after failureThreshold failures', () async {
      final cb = CircuitBreaker(
        failureThreshold: 3,
        resetTimeout: const Duration(seconds: 60),
      );

      for (var i = 0; i < 3; i++) {
        try {
          await cb.execute(() => Future<void>.error(Exception('DB error')));
        } catch (_) {}
      }

      expect(cb.state, equals(CircuitState.open));
      expect(cb.isOpen, isTrue);
    });

    test('throws CircuitOpenError when OPEN', () async {
      final cb = CircuitBreaker(
        failureThreshold: 1,
        resetTimeout: const Duration(seconds: 60),
      );

      // Trigger one failure to open the circuit
      try {
        await cb.execute(() => Future<void>.error(Exception('error')));
      } catch (_) {}

      expect(
        () => cb.execute(() async => 42),
        throwsA(isA<CircuitOpenError>()),
      );
    });

    test('transitions to HALF-OPEN after resetTimeout', () async {
      final cb = CircuitBreaker(
        failureThreshold: 1,
        resetTimeout: Duration.zero, // immediate
      );

      try {
        await cb.execute(() => Future<void>.error(Exception('error')));
      } catch (_) {}

      // With Duration.zero reset, should immediately be halfOpen on next call
      await Future<void>.delayed(Duration.zero);

      // Trigger transition check
      try {
        await cb.execute(() async => 1);
      } catch (_) {}

      // After a successful probe, should be CLOSED or HALF-OPEN
      expect(cb.state, anyOf(CircuitState.closed, CircuitState.halfOpen));
    });

    test('resets to CLOSED state manually', () async {
      final cb = CircuitBreaker(failureThreshold: 1);
      try {
        await cb.execute(() => Future<void>.error(Exception()));
      } catch (_) {}
      expect(cb.isOpen, isTrue);
      cb.reset();
      expect(cb.isClosed, isTrue);
      expect(cb.consecutiveFailures, equals(0));
    });

    test('consecutiveFailures increments on each failure', () async {
      final cb = CircuitBreaker(failureThreshold: 10);
      for (var i = 0; i < 3; i++) {
        try {
          await cb.execute(() => Future<void>.error(Exception()));
        } catch (_) {}
      }
      expect(cb.consecutiveFailures, equals(3));
    });

    test('successfulexecution resets consecutiveFailures', () async {
      final cb = CircuitBreaker(failureThreshold: 10);
      try {
        await cb.execute(() => Future<void>.error(Exception()));
      } catch (_) {}
      expect(cb.consecutiveFailures, equals(1));
      await cb.execute(() async => 'ok');
      expect(cb.consecutiveFailures, equals(0));
    });

    test('CircuitOpenError has correct properties', () async {
      final cb = CircuitBreaker(
        failureThreshold: 1,
        resetTimeout: const Duration(seconds: 10),
      );
      try {
        await cb.execute(() => Future<void>.error(Exception()));
      } catch (_) {}

      try {
        await cb.execute(() async => 'test');
        fail('Expected CircuitOpenError');
      } on CircuitOpenError catch (e) {
        expect(e.failureThreshold, equals(1));
        expect(e.resetTimeout, equals(const Duration(seconds: 10)));
        expect(e.openedAt, isNotNull);
      }
    });
  });
}
