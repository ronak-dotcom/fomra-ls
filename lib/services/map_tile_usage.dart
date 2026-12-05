import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Which map service a tile came from, and whether it is street or
/// satellite.
typedef TileSource = ({String provider, String layer});

/// Counts the map tiles the app loads, per day, provider and layer, and adds
/// them to `map_tile_usage` about once a minute. Also knows this month's
/// Google satellite count against its limit, so Google is used only while
/// it is inside the free allowance.
class MapTileUsage with WidgetsBindingObserver {
  MapTileUsage._();
  static final MapTileUsage instance = MapTileUsage._();

  /// Used when the limit has not been read yet: 90% of the 70,000 free calls
  /// a month that India pricing gives each Google Maps product (the lowest
  /// figure Google shows; Settings › Map usage holds the real limit).
  static const defaultGoogleLimit = 63000;

  static const _flushEvery = Duration(seconds: 45);
  static const _flushAt = 300;
  static const _statusEvery = Duration(minutes: 2);

  /// 'YYYY-MM-DD|provider|layer' → tiles not yet saved.
  final Map<String, int> _pending = {};
  int _pendingGoogle = 0;
  int _googleMonth = 0;
  int _googleLimit = defaultGoogleLimit;
  bool _statusKnown = false;
  DateTime? _statusAt;
  Timer? _timer;
  bool _flushing = false;
  bool _observing = false;

  /// When saving last failed (offline): wait a while before trying again,
  /// not on every tile.
  DateTime? _failedAt;

  /// For tests: what the day is (local time).
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  /// Tile address → its source; null for anything that is not a map tile
  /// service we know.
  static TileSource? sourceOf(String url) {
    final u = url.toLowerCase();
    if (u.contains('tile.googleapis.com/v1/2dtiles')) {
      return (provider: 'google', layer: 'satellite');
    }
    if (u.contains('api.maptiler.com/maps/')) {
      final satellite = u.contains('/maps/hybrid/') ||
          u.contains('/maps/satellite') ||
          u.contains('/tiles/satellite');
      return (provider: 'maptiler', layer: satellite ? 'satellite' : 'street');
    }
    if (u.contains('tile.openstreetmap.org')) {
      return (provider: 'osm', layer: 'street');
    }
    if (u.contains('arcgisonline.com') && u.contains('world_imagery')) {
      return (provider: 'esri', layer: 'satellite');
    }
    return null;
  }

  static String _day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// One tile requested.
  void record(String url) {
    final s = sourceOf(url);
    if (s == null) return;
    final key = '${_day(clock())}|${s.provider}|${s.layer}';
    _pending[key] = (_pending[key] ?? 0) + 1;
    if (s.provider == 'google') _pendingGoogle++;
    _watchLifecycle();
    final failed = _failedAt;
    final backingOff =
        failed != null && clock().difference(failed) < _flushEvery;
    if (pendingTotal >= _flushAt && !backingOff) {
      unawaited(flush());
    } else {
      _timer ??= Timer(_flushEvery, () {
        _timer = null;
        unawaited(flush());
      });
    }
  }

  int get pendingTotal => _pending.values.fold(0, (s, n) => s + n);

  @visibleForTesting
  Map<String, int> get pending => Map.unmodifiable(_pending);

  /// This month's Google tiles (saved plus not yet saved).
  int get googleThisMonth => _googleMonth + _pendingGoogle;
  int get googleLimit => _googleLimit;

  /// Google satellite may be used: its month count is known and under the
  /// limit. Unknown (not signed in yet, offline) means no — the MapTiler /
  /// Esri satellite is used, which costs nothing.
  bool get googleAllowed {
    if (!_statusKnown || _statusStale) unawaited(refreshStatus());
    return _statusKnown && googleThisMonth < _googleLimit;
  }

  bool get _statusStale {
    final at = _statusAt;
    return at == null || clock().difference(at) > _statusEvery;
  }

  Future<void>? _refreshing;

  /// Reads this month's Google count and the limit.
  Future<void> refreshStatus() =>
      _refreshing ??= _refreshStatus().whenComplete(() => _refreshing = null);

  Future<void> _refreshStatus() async {
    // Throttle failures too: mark the attempt before it can fail.
    _statusAt = clock();
    try {
      final res = await Supabase.instance.client.rpc('map_tile_google_status');
      _applyStatus(res);
    } catch (e) {
      debugPrint('[map-tiles] status: $e');
    }
  }

  void _applyStatus(dynamic res) {
    if (res is! Map) return;
    _googleMonth = (res['month'] as num?)?.toInt() ?? _googleMonth;
    _googleLimit = (res['limit'] as num?)?.toInt() ?? _googleLimit;
    _statusKnown = true;
    _statusAt = clock();
  }

  /// Saves the counts not yet saved. On failure they stay for next time.
  Future<void> flush() async {
    if (_flushing || _pending.isEmpty) return;
    _flushing = true;
    _timer?.cancel();
    _timer = null;
    final batch = Map<String, int>.from(_pending);
    final google = _pendingGoogle;
    try {
      final rows = [
        for (final e in batch.entries)
          if (e.key.split('|') case [final day, final provider, final layer])
            {
              'day': day,
              'provider': provider,
              'layer': layer,
              'tiles': e.value
            },
      ];
      final res = await Supabase.instance.client
          .rpc('map_tile_usage_add', params: {'p_rows': rows});
      // Take off what was saved; tiles counted meanwhile stay pending.
      for (final e in batch.entries) {
        final left = (_pending[e.key] ?? 0) - e.value;
        if (left > 0) {
          _pending[e.key] = left;
        } else {
          _pending.remove(e.key);
        }
      }
      _pendingGoogle = (_pendingGoogle - google).clamp(0, 1 << 30);
      _failedAt = null;
      _applyStatus(res);
    } catch (e) {
      _failedAt = clock();
      debugPrint('[map-tiles] flush: $e');
    } finally {
      _flushing = false;
      if (_pending.isNotEmpty) {
        _timer ??= Timer(_flushEvery, () {
          _timer = null;
          unawaited(flush());
        });
      }
    }
  }

  void _watchLifecycle() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
  }

  /// Save before the app goes to the background or the tab is hidden.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(flush());
  }

  @visibleForTesting
  void debugReset() {
    _pending.clear();
    _pendingGoogle = 0;
    _googleMonth = 0;
    _googleLimit = defaultGoogleLimit;
    _statusKnown = false;
    _statusAt = null;
    _timer?.cancel();
    _timer = null;
    _failedAt = null;
  }

  @visibleForTesting
  void debugSetStatus({required int month, required int limit}) =>
      _applyStatus({'month': month, 'limit': limit});
}
