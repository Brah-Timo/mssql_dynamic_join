/// Sealed hierarchy that represents all non-equality SQL conditions
/// that can be passed as `where` / `having` map values to
/// [MSSQLJoinEngine.query].
///
/// End-users never instantiate these classes directly — they call the
/// convenience factory functions exported by the package:
/// [between], [like], [gt], [lt], [gte], [lte], [neq], [notNull].
///
/// [ConditionBuilder] checks `value is <Subtype>` at build time to emit
/// the correct SQL fragment.
sealed class SqlCondition {
  const SqlCondition();
}

// ─── BETWEEN ─────────────────────────────────────────────────────────────────

/// Represents a `BETWEEN @start AND @end` condition.
///
/// Created by the [between] factory function.
///
/// ```dart
/// where: {
///   'orders.order_date': between(DateTime(2026,4,1), DateTime(2026,4,30)),
/// }
/// ```
final class BetweenCondition extends SqlCondition {
  /// The lower bound of the range (inclusive).
  final dynamic start;

  /// The upper bound of the range (inclusive).
  final dynamic end;

  /// Creates a [BetweenCondition].
  const BetweenCondition(this.start, this.end);

  @override
  String toString() => 'BETWEEN($start, $end)';
}

// ─── LIKE ─────────────────────────────────────────────────────────────────────

/// Represents a `LIKE @pattern` condition.
///
/// Created by the [like] factory function.
///
/// ```dart
/// where: {'customers.name': like('%Smith%')}
/// ```
final class LikeCondition extends SqlCondition {
  /// The LIKE pattern, including any `%` or `_` wildcards.
  final String pattern;

  /// Creates a [LikeCondition].
  const LikeCondition(this.pattern);

  @override
  String toString() => "LIKE('$pattern')";
}

// ─── NOT LIKE ─────────────────────────────────────────────────────────────────

/// Represents a `NOT LIKE @pattern` condition.
///
/// Created by the [notLike] factory function.
final class NotLikeCondition extends SqlCondition {
  /// The LIKE pattern to negate.
  final String pattern;

  /// Creates a [NotLikeCondition].
  const NotLikeCondition(this.pattern);

  @override
  String toString() => "NOT LIKE('$pattern')";
}

// ─── COMPARISON ──────────────────────────────────────────────────────────────

/// Represents a binary comparison condition (`>`, `<`, `>=`, `<=`, `<>`).
///
/// Created by [gt], [lt], [gte], [lte], [neq] factory functions.
///
/// ```dart
/// where: {'orders.total': gt(500)}
/// ```
final class CompareCondition extends SqlCondition {
  /// One of: `'>'`, `'<'`, `'>='`, `'<='`, `'<>'`.
  final String operator;

  /// The right-hand-side value for the comparison.
  final dynamic value;

  /// Creates a [CompareCondition].
  const CompareCondition(this.operator, this.value);

  @override
  String toString() => '$operator($value)';
}

// ─── IS NOT NULL sentinel ────────────────────────────────────────────────────

/// Marker class used when a `where` value should generate `IS NOT NULL`.
///
/// Use the exported [notNull] singleton:
///
/// ```dart
/// where: {'orders.shipped_at': notNull}
/// ```
final class NotNullSentinel extends SqlCondition {
  const NotNullSentinel._();

  @override
  String toString() => 'IS NOT NULL';
}

// ─── Factory functions ────────────────────────────────────────────────────────

/// Creates a `BETWEEN` condition for range queries.
///
/// ```dart
/// where: {'orders.order_date': between(DateTime(2026,4,1), DateTime(2026,4,30))}
/// ```
BetweenCondition between(dynamic start, dynamic end) =>
    BetweenCondition(start, end);

/// Creates a `LIKE` pattern condition.
///
/// Use `%` for any sequence of characters, `_` for a single character:
/// ```dart
/// where: {'customers.email': like('%@gmail.com')}
/// ```
LikeCondition like(String pattern) => LikeCondition(pattern);

/// Creates a `NOT LIKE` pattern condition.
NotLikeCondition notLike(String pattern) => NotLikeCondition(pattern);

/// Creates a `> value` condition.
CompareCondition gt(dynamic value) => CompareCondition('>', value);

/// Creates a `< value` condition.
CompareCondition lt(dynamic value) => CompareCondition('<', value);

/// Creates a `>= value` condition.
CompareCondition gte(dynamic value) => CompareCondition('>=', value);

/// Creates a `<= value` condition.
CompareCondition lte(dynamic value) => CompareCondition('<=', value);

/// Creates a `<> value` (not-equal) condition.
CompareCondition neq(dynamic value) => CompareCondition('<>', value);

/// Singleton sentinel that generates `IS NOT NULL` in SQL.
///
/// ```dart
/// where: {'orders.shipped_at': notNull}
/// ```
const notNull = NotNullSentinel._();
