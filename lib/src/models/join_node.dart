import 'join_type.dart';
import 'relation.dart';

/// Represents a single table in the resolved JOIN chain.
///
/// [JoinNode] objects are produced by [JoinResolver.resolve] and consumed by
/// [SqlBuilder] to emit the `JOIN … ON …` clauses in the correct order.
///
/// This is an **internal** model — it is not exported from the package's
/// public barrel file.
final class JoinNode {
  /// The real database table name, e.g. `'customers'`.
  final String tableName;

  /// The SQL alias assigned by [AliasManager].
  ///
  /// For the first occurrence of a table, [alias] == [tableName].
  /// For subsequent occurrences (self-joins), the alias becomes
  /// `tableName_2`, `tableName_3`, etc.
  final String alias;

  /// The [Relation] object that connects [parentTable] → this node.
  ///
  /// `null` only for the root table (the `FROM` table).
  final Relation? relationFromParent;

  /// The **alias** of the parent table in the JOIN chain.
  ///
  /// `null` only for the root table.
  final String? parentAlias;

  /// Creates a [JoinNode].
  const JoinNode({
    required this.tableName,
    required this.alias,
    this.relationFromParent,
    this.parentAlias,
  });

  /// Emits the full `JOIN … AS … ON …` SQL fragment for this node.
  ///
  /// Returns an empty string for the root node (no parent relation).
  ///
  /// Example output:
  /// ```sql
  /// INNER JOIN [customers] AS [customers]
  ///     ON [orders].[customer_id] = [customers].[id]
  /// ```
  String toJoinClause() {
    if (relationFromParent == null || parentAlias == null) return '';

    final rel = relationFromParent!;
    final joinKeyword = rel.joinType.sql;

    // We bracket-quote every identifier to handle reserved words and
    // non-standard characters in user-defined table/column names.
    return '$joinKeyword [$tableName] AS [$alias]\n'
        '    ON [$parentAlias].[${rel.foreignKey}]'
        ' = [$alias].[${rel.referencedKey}]';
  }

  /// Convenience: the [JoinType] of the incoming relation (or `null` for root).
  JoinType? get joinType => relationFromParent?.joinType;

  @override
  String toString() =>
      'JoinNode(table: $tableName, alias: $alias, parent: $parentAlias)';
}
