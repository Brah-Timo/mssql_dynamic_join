import 'package:mssql_dynamic_join/src/resilience/retry_policy.dart';
import 'package:test/test.dart';

void main() {
  group('RetryPolicy', () {
    test('succeeds on first attempt without retry', () async {
      final policy = const RetryPolicy(maxAttempts: 3);
      var callCount = 0;
      final result = await policy.execute(() async {
        callCount++;
        return 42;
      });
      expect(result, equals(42));
      expect(callCount, equals(1));
    });

    test('retries on failure and succeeds on second attempt', () async {
      final policy = RetryPolicy(
        maxAttempts: 3,
        baseDelay: Duration.zero,
      );
      var callCount = 0;
      final result = await policy.execute<int>(() async {
        callCount++;
        if (callCount < 2) throw Exception('temporary error');
        return 99;
      });
      expect(result, equals(99));
      expect(callCount, equals(2));
    });

    test('exhausts maxAttempts and rethrows', () async {
      final policy = RetryPolicy(
        maxAttempts: 3,
        baseDelay: Duration.zero,
      );
      await expectLater(
        policy.execute<int>(() async => throw Exception('always fails')),
        throwsA(isA<Exception>()),
      );
    });

    test('noRetry policy does not retry', () async {
      var callCount = 0;
      try {
        await RetryPolicy.noRetry.execute<int>(() async {
          callCount++;
          throw Exception('fail');
        });
      } catch (_) {}
      expect(callCount, equals(1));
    });

    test('toString includes configuration', () {
      const p = RetryPolicy(maxAttempts: 5);
      expect(p.toString(), contains('maxAttempts: 5'));
    });
  });
}
