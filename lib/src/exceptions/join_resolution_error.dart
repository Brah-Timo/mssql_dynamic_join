/// Thrown by [JoinResolver] when no path exists between the root table
/// and one or more of the required tables.
///
/// This typically means:
/// - A table is referenced in `select` / `where` that has no relation
///   defined in the engine's relations map.
/// - The relation chain is broken (e.g. `A → B` exists but `B → C` was
///   forgotten, and `C` is requested).
///
/// **Resolution**: add the missing [Relation] entry to your engine's
/// `relations` map and re-run.
final class JoinResolutionError implements Exception {
  /// Human-readable explanation of what path could not be resolved.
  final String message;

  /// The root table from which resolution started.
  final String? rootTable;

  /// The table that could not be reached.
  final String? unreachableTable;

  /// Creates a [JoinResolutionError].
  const JoinResolutionError(
    this.message, {
    this.rootTable,
    this.unreachableTable,
  });

  @override
  String toString() {
    final sb = StringBuffer('JoinResolutionError: $message');
    if (rootTable != null) sb.write('\n  Root table    : $rootTable');
    if (unreachableTable != null) {
      sb.write('\n  Unreachable   : $unreachableTable');
    }
    sb.write(
      '\n  Hint: Ensure a Relation chain exists in your MSSQLJoinEngine '
      'relations map.',
    );
    return sb.toString();
  }
}
