import 'package:meta/meta.dart';

import 'join_type.dart';

/// Describes a directed JOIN relationship between two database tables.
///
/// A [Relation] is always declared from the perspective of the **source**
/// table.  For example, if `orders` has a `customer_id` column that
/// references `customers.id`, you would write:
///
/// ```dart
/// 'orders': {
///   'customer': Relation('customers', 'customer_id', 'id'),
/// }
/// ```
///
/// ### Priority (ambiguous path resolution)
///
/// When multiple shortest paths exist between two tables, [priority] is used
/// to prefer one path over another.  Higher values win.
///
/// ```dart
/// Relation('customers', 'customer_id', 'id', priority: 10)
/// ```
///
/// If two paths share the **same** priority and no other tie-breaker exists,
/// [JoinResolver] throws [AmbiguousJoinPathError].
///
/// ### JOIN type
///
/// The default [joinType] is [JoinType.inner].  Override it with the named
/// parameter when you need a different strategy:
///
/// ```dart
/// Relation('customers', 'customer_id', 'id', joinType: JoinType.left)
/// ```
@immutable
final class Relation {
  /// The name of the referenced (target) table in the database.
  final String targetTable;

  /// The column in the **source** table that holds the foreign-key value.
  final String foreignKey;

  /// The column in [targetTable] that [foreignKey] references.
  ///
  /// Usually the primary key, but any uniquely-indexed column is valid.
  final String referencedKey;

  /// The SQL JOIN strategy to use when linking the two tables.
  ///
  /// Defaults to [JoinType.inner].
  final JoinType joinType;

  /// Path resolution priority for ambiguous-path detection.
  ///
  /// When multiple equal-length paths exist from a source to a target,
  /// the path whose **minimum** relation priority is highest is preferred.
  /// Two paths that tie on priority cause [AmbiguousJoinPathError].
  ///
  /// Defaults to `0` (no preference).
  final int priority;

  /// Creates an immutable relation descriptor.
  ///
  /// - [targetTable]   — name of the referenced table.
  /// - [foreignKey]    — FK column in the source table.
  /// - [referencedKey] — PK / unique column in [targetTable].
  /// - [joinType]      — JOIN strategy (default: [JoinType.inner]).
  /// - [priority]      — path preference weight (higher = preferred).
  const Relation(
    this.targetTable,
    this.foreignKey,
    this.referencedKey, {
    this.joinType = JoinType.inner,
    this.priority = 0,
  });

  /// Returns a copy of this relation with a different [JoinType].
  Relation withJoinType(JoinType type) => Relation(
        targetTable,
        foreignKey,
        referencedKey,
        joinType: type,
        priority: priority,
      );

  /// Returns a copy of this relation with a different [priority].
  Relation withPriority(int p) => Relation(
        targetTable,
        foreignKey,
        referencedKey,
        joinType: joinType,
        priority: p,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Relation &&
          runtimeType == other.runtimeType &&
          targetTable == other.targetTable &&
          foreignKey == other.foreignKey &&
          referencedKey == other.referencedKey &&
          joinType == other.joinType &&
          priority == other.priority;

  @override
  int get hashCode =>
      Object.hash(targetTable, foreignKey, referencedKey, joinType, priority);

  @override
  String toString() =>
      'Relation($targetTable: $foreignKey → $referencedKey '
      '[${joinType.sql}] priority=$priority)';
}
