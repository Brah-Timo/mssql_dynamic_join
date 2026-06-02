/// Thrown by [JoinResolver] when multiple equal-priority shortest JOIN paths
/// exist between [rootTable] and [targetTable] and no unambiguous winner
/// can be selected automatically.
///
/// ### Resolving ambiguity
///
/// Assign a higher [Relation.priority] to the path you want the engine to
/// prefer:
///
/// ```dart
/// 'orders': {
///   // Preferred path — higher priority wins
///   'customer_direct': Relation(
///     'customers', 'customer_id', 'id',
///     priority: 10,
///   ),
///   // Alternative path through invoices
///   'customer_via_invoice': Relation(
///     'invoices', 'invoice_id', 'id',
///   ),
/// }
/// ```
final class AmbiguousJoinPathError implements Exception {
  /// The root (FROM) table of the query that triggered resolution.
  final String rootTable;

  /// The target table that could be reached via multiple equal paths.
  final String targetTable;

  /// A description of each competing path, for debugging.
  final List<String> competingPaths;

  /// Human-readable description of the error.
  final String message;

  /// Creates an [AmbiguousJoinPathError].
  const AmbiguousJoinPathError({
    required this.rootTable,
    required this.targetTable,
    required this.competingPaths,
    required this.message,
  });

  @override
  String toString() =>
      'AmbiguousJoinPathError: $message\n'
      '  root: $rootTable\n'
      '  target: $targetTable\n'
      '  competing paths:\n'
      '${competingPaths.map((p) => '    • $p').join('\n')}';
}
