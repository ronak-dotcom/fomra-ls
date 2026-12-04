/// One row of `map_tile_usage`.
class MapTileUsageRow {
  final DateTime day;
  final String provider;
  final String layer;
  final int tiles;

  const MapTileUsageRow({
    required this.day,
    required this.provider,
    required this.layer,
    required this.tiles,
  });

  static MapTileUsageRow? fromRow(Map<String, dynamic> r) {
    final day = DateTime.tryParse('${r['day'] ?? ''}');
    if (day == null) return null;
    return MapTileUsageRow(
      day: DateTime(day.year, day.month, day.day),
      provider: '${r['provider'] ?? ''}',
      layer: '${r['layer'] ?? ''}',
      tiles: (r['tiles'] as num?)?.toInt() ?? 0,
    );
  }

  bool get isGoogle => provider == 'google';

  /// Free satellite (MapTiler / Esri) — Google is counted on its own.
  bool get isFreeSatellite => layer == 'satellite' && !isGoogle;
  bool get isStreet => layer == 'street';
}

/// Tiles for one day: street map, free satellite, Google satellite.
class MapUsageDay {
  final DateTime day;
  final int street;
  final int satellite;
  final int google;

  const MapUsageDay(this.day,
      {this.street = 0, this.satellite = 0, this.google = 0});

  int get total => street + satellite + google;
}

/// Settings › Map usage: the last days one by one and this month's totals.
class MapUsageSummary {
  /// Newest first; days with nothing loaded included (as 0).
  final List<MapUsageDay> days;
  final MapUsageDay month;

  const MapUsageSummary(this.days, this.month);

  factory MapUsageSummary.of(
    Iterable<MapTileUsageRow> rows, {
    required DateTime today,
    int dayCount = 14,
  }) {
    final t = DateTime(today.year, today.month, today.day);
    MapUsageDay sum(DateTime day, Iterable<MapTileUsageRow> rs) => MapUsageDay(
          day,
          street: rs.where((r) => r.isStreet).fold(0, (s, r) => s + r.tiles),
          satellite:
              rs.where((r) => r.isFreeSatellite).fold(0, (s, r) => s + r.tiles),
          google: rs.where((r) => r.isGoogle).fold(0, (s, r) => s + r.tiles),
        );
    final list = rows.toList();
    return MapUsageSummary(
      [
        for (var i = 0; i < dayCount; i++)
          if (DateTime(t.year, t.month, t.day - i) case final d)
            sum(d, list.where((r) => r.day == d)),
      ],
      sum(
        DateTime(t.year, t.month),
        list.where((r) => r.day.year == t.year && r.day.month == t.month),
      ),
    );
  }
}
