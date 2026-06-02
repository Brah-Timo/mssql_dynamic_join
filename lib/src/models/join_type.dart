/// The SQL JOIN strategy to apply when connecting two tables.
///
/// Mirrors the four standard ANSI JOIN types supported by
/// Microsoft SQL Server.
enum JoinType {
  /// `INNER JOIN` — returns only rows with a match in both tables.
  ///
  /// This is the default type used by [Relation] when no explicit
  /// [JoinType] is supplied.
  inner,

  /// `LEFT [OUTER] JOIN` — returns all rows from the left table,
  /// and matched rows from the right table (NULL when no match).
  left,

  /// `RIGHT [OUTER] JOIN` — returns all rows from the right table,
  /// and matched rows from the left table (NULL when no match).
  right,

  /// `FULL OUTER JOIN` — returns all rows from both tables,
  /// with NULL on the side that has no match.
  fullOuter;

  /// The SQL keyword fragment used in a JOIN clause, e.g. `"INNER JOIN"`.
  String get sql {
    return switch (this) {
      JoinType.inner => 'INNER JOIN',
      JoinType.left => 'LEFT JOIN',
      JoinType.right => 'RIGHT JOIN',
      JoinType.fullOuter => 'FULL OUTER JOIN',
    };
  }
}
