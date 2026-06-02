/// Thrown by [SqlBuilder] or [ConditionBuilder] when the engine cannot
/// construct a valid SQL statement from the provided [QueryOptions].
///
/// Common causes:
/// - A `select` list is empty.
/// - An unsupported value type was passed as a `where` condition.
/// - A column reference is malformed (e.g. more than one `.` separator).
/// - `offset` is specified without `orderBy` (MSSQL requires ORDER BY for
///   OFFSET / FETCH NEXT).
final class QueryBuildError implements Exception {
  /// Human-readable explanation of what went wrong during SQL construction.
  final String message;

  /// The field / parameter name that caused the error, if applicable.
  final String? field;

  /// Creates a [QueryBuildError].
  const QueryBuildError(this.message, {this.field});

  @override
  String toString() {
    final sb = StringBuffer('QueryBuildError: $message');
    if (field != null) sb.write('\n  Field: $field');
    return sb.toString();
  }
}
