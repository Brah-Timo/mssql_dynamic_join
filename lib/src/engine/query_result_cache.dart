/// A TTL-based, LRU result cache for complete query results.
///
/// Unlike [JoinPathCache] which caches the structural JOIN resolution,
/// [QueryResultCache] caches the actual **row data** returned by the database.
///
/// ### When to use
///
/// - Reference data that rarely changes (categories, countries, lookup tables).
/// - Reports with expensive aggregations that are acceptable to serve slightly
///   stale.
///
/// ### When NOT to use
///
/// - Real-time transactional data (orders, inventory).
/// - Any data that must reflect the current DB state immediately.
///
/// ### Thread safety
///
/// Dart's event loop ensures no concurrent mutation — safe to share.
final class QueryResultCache {
  final int maxSize;
  final Duration ttl;

  /// LRU store: cache key → [_CachedResult].
  final Map<String, _CachedResult> _store = {};

  int _hits = 0;
  int _misses = 0;
  int _evictions = 0;

  /// Creates a [QueryResultCache].
  ///
  /// - [maxSize] — max entries; `0` disables the cache.
  /// - [ttl]     — how long entries remain valid.
  QueryResultCache({
    this.maxSize = 500,
    this.ttl = const Duration(minutes: 5),
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Access
  // ──────────────────────────────────────────────────────────────────────────

  /// Returns the cached rows for [key], or `null` on a miss / expiry.
  List<Map<String, dynamic>>? get(String key) {
    if (maxSize == 0) return null;

    final entry = _store.remove(key);
    if (entry == null) {
      _misses++;
      return null;
    }

    if (DateTime.now().difference(entry.storedAt) > ttl) {
      _misses++;
      _evictions++;
      return null; // expired — don't re-insert
    }

    // Re-insert at end (most recently used)
    _store[key] = entry;
    _hits++;
    return List.unmodifiable(entry.rows);
  }

  /// Stores [rows] under [key].
  void put(String key, List<Map<String, dynamic>> rows) {
    if (maxSize == 0) return;

    // Evict LRU when full
    if (_store.length >= maxSize && !_store.containsKey(key)) {
      _store.remove(_store.keys.first);
      _evictions++;
    }

    _store.remove(key);
    _store[key] = _CachedResult(List.unmodifiable(rows), DateTime.now());
  }

  /// Removes all entries.
  void clear() => _store.clear();

  /// Removes entries whose key contains [tableName].
  void invalidate(String tableName) {
    _store.removeWhere((k, _) => k.contains(tableName));
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Statistics
  // ──────────────────────────────────────────────────────────────────────────

  /// Cache hits since last [resetStats].
  int get hits => _hits;

  /// Cache misses since last [resetStats].
  int get misses => _misses;

  /// Entries evicted due to LRU or TTL expiry since last [resetStats].
  int get evictions => _evictions;

  /// Total lookups.
  int get lookups => _hits + _misses;

  /// Hit ratio `[0.0, 1.0]`.
  double get hitRatio => lookups == 0 ? 0.0 : _hits / lookups;

  /// Current number of entries.
  int get size => _store.length;

  /// Resets hit/miss/eviction counters.
  void resetStats() {
    _hits = 0;
    _misses = 0;
    _evictions = 0;
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Key helpers
  // ──────────────────────────────────────────────────────────────────────────

  /// Builds a cache key from [sql] and [params].
  static String buildKey(String sql, Map<String, dynamic> params) {
    if (params.isEmpty) return sql;
    final sorted = params.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final paramStr = sorted.map((e) => '${e.key}=${e.value}').join('&');
    return '$sql|$paramStr';
  }
}

// ─── Internal entry ───────────────────────────────────────────────────────────

final class _CachedResult {
  final List<Map<String, dynamic>> rows;
  final DateTime storedAt;
  _CachedResult(this.rows, this.storedAt);
}
