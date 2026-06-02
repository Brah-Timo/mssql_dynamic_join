import '../models/join_node.dart';

/// A **Least-Recently-Used (LRU)** cache for resolved JOIN paths.
///
/// [JoinResolver] stores the result of each BFS traversal here so that
/// identical queries skip the graph walk entirely on subsequent calls.
///
/// ### Key format
///
/// The cache key is composed of:
/// - The root (FROM) table name.
/// - The sorted, pipe-separated set of required table names.
///
/// Example: `orders|customers|products`
///
/// ### Thread safety
///
/// Dart's single-threaded event loop guarantees that no two synchronous
/// operations can interleave, so no explicit locking is needed.
///
/// ### Disabling the cache
///
/// Pass `maxSize: 0` to [JoinPathCache] to disable caching entirely; all
/// operations become no-ops.
final class JoinPathCache {
  final int maxSize;

  /// Insertion-ordered map used as the LRU backing store.
  ///
  /// The *first* key is the least-recently-used entry.
  final Map<String, _CacheEntry> _store = {};

  /// Total number of cache lookups.
  int _hits = 0;

  /// Total number of cache misses.
  int _misses = 0;

  /// Creates a [JoinPathCache] with the given [maxSize].
  ///
  /// Set [maxSize] to `0` to disable caching.
  JoinPathCache({this.maxSize = 1000});

  // ──────────────────────────────────────────────────────────────────────────
  // Public API
  // ──────────────────────────────────────────────────────────────────────────

  /// Returns the cached [List<JoinNode>] for [key], or `null` on a miss.
  ///
  /// A hit moves the entry to the most-recently-used position.
  List<JoinNode>? get(String key) {
    if (maxSize == 0) return null;

    final entry = _store.remove(key);
    if (entry == null) {
      _misses++;
      return null;
    }

    // Re-insert at end (most recently used)
    _store[key] = entry;
    _hits++;
    return List.unmodifiable(entry.nodes);
  }

  /// Stores [nodes] under [key].
  ///
  /// If [maxSize] is reached, the least-recently-used entry is evicted first.
  void put(String key, List<JoinNode> nodes) {
    if (maxSize == 0) return;

    // Evict LRU when full
    if (_store.length >= maxSize && !_store.containsKey(key)) {
      _store.remove(_store.keys.first);
    }

    // Remove old entry so re-insert moves it to end
    _store.remove(key);
    _store[key] = _CacheEntry(List.unmodifiable(nodes));
  }

  /// Removes all entries from the cache.
  void clear() => _store.clear();

  /// Invalidates any entry whose key contains [tableName].
  ///
  /// Useful when a schema change makes previously-cached paths stale.
  void invalidate(String tableName) {
    _store.removeWhere((key, _) => key.contains(tableName));
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Statistics
  // ──────────────────────────────────────────────────────────────────────────

  /// Number of successful cache lookups since last [resetStats].
  int get hits => _hits;

  /// Number of failed cache lookups since last [resetStats].
  int get misses => _misses;

  /// Total lookup attempts (hits + misses) since last [resetStats].
  int get lookups => _hits + _misses;

  /// Hit ratio as a value in `[0.0, 1.0]`, or `0.0` if no lookups yet.
  double get hitRatio => lookups == 0 ? 0.0 : _hits / lookups;

  /// Resets hit/miss counters without clearing the cache contents.
  void resetStats() {
    _hits = 0;
    _misses = 0;
  }

  /// Current number of entries in the cache.
  int get size => _store.length;

  // ──────────────────────────────────────────────────────────────────────────
  // Key helpers
  // ──────────────────────────────────────────────────────────────────────────

  /// Builds a canonical cache key from [rootTable] and [requiredTables].
  static String buildKey(String rootTable, Set<String> requiredTables) {
    final sorted = requiredTables.toList()..sort();
    return '$rootTable|${sorted.join('|')}';
  }
}

// ─── Internal entry ───────────────────────────────────────────────────────────

final class _CacheEntry {
  final List<JoinNode> nodes;
  _CacheEntry(this.nodes);
}
