import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/config/counting_tile_provider.dart';
import 'package:fomra_ls/models/map_usage.dart';
import 'package:fomra_ls/services/map_tile_usage.dart';

const _google = 'https://tile.googleapis.com/v1/2dtiles/16/46000/30000'
    '?session=abc&key=k';
const _hybrid =
    'https://api.maptiler.com/maps/hybrid/256/16/46000/30000.jpg?key=k';
const _streets =
    'https://api.maptiler.com/maps/streets-v4/256/16/46000/30000.png?key=k';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final usage = MapTileUsage.instance;
  setUp(() {
    usage.debugReset();
    usage.clock = () => DateTime(2026, 12, 4, 14);
  });

  test('tile addresses are sorted by service and street / satellite', () {
    expect(MapTileUsage.sourceOf(_google),
        (provider: 'google', layer: 'satellite'));
    expect(MapTileUsage.sourceOf(_hybrid),
        (provider: 'maptiler', layer: 'satellite'));
    expect(MapTileUsage.sourceOf(_streets),
        (provider: 'maptiler', layer: 'street'));
    expect(MapTileUsage.sourceOf('https://tile.openstreetmap.org/16/1/2.png'),
        (provider: 'osm', layer: 'street'));
    expect(
        MapTileUsage.sourceOf('https://server.arcgisonline.com/ArcGIS/rest/'
            'services/World_Imagery/MapServer/tile/16/2/1'),
        (provider: 'esri', layer: 'satellite'));
    expect(MapTileUsage.sourceOf('https://example.com/a.png'), isNull);
  });

  test('tiles are counted per day, service and layer', () {
    usage.record(_google);
    usage.record(_google);
    usage.record(_streets);
    usage.record('https://example.com/a.png'); // not a map tile
    expect(usage.pending, {
      '2026-12-04|google|satellite': 2,
      '2026-12-04|maptiler|street': 1,
    });
    expect(usage.googleThisMonth, 2);
  });

  test('Google only while the month is known and under the limit', () {
    // Not known yet (e.g. not signed in): the free satellite.
    expect(usage.googleAllowed, isFalse);
    usage.debugSetStatus(month: 89000, limit: 90000);
    expect(usage.googleAllowed, isTrue);
    // Tiles not yet saved count too.
    for (var i = 0; i < 1000; i++) {
      usage.record(_google);
    }
    expect(usage.googleThisMonth, 90000);
    expect(usage.googleAllowed, isFalse);
  });

  testWidgets('a tile is counted when it loads, not when served again',
      (t) async {
    final inner = MemoryImage(TileProviderTestImage.bytes);
    final image = CountedImage(inner, _google);
    final key = await image.obtainKey(ImageConfiguration.empty);
    expect(key, same(inner)); // the cache key stays the tile's own
    image.loadImage(key, (buffer, {getTargetSize}) {
      return ui.instantiateImageCodecFromBuffer(buffer);
    });
    expect(usage.pending['2026-12-04|google|satellite'], 1);
    usage.debugReset(); // no flush timer left behind
  });

  test('Settings › Map usage: days and this month', () {
    MapTileUsageRow row(int day, String provider, String layer, int n) =>
        MapTileUsageRow(
            day: DateTime(2026, day > 4 ? 11 : 12, day),
            provider: provider,
            layer: layer,
            tiles: n);
    final s = MapUsageSummary.of([
      row(4, 'maptiler', 'street', 300),
      row(4, 'google', 'satellite', 120),
      row(4, 'esri', 'satellite', 10),
      row(3, 'maptiler', 'satellite', 50),
      row(30, 'maptiler', 'street', 999), // 30 Nov: not this month
    ], today: DateTime(2026, 12, 4, 15));
    expect(s.days.first.day, DateTime(2026, 12, 4));
    expect([s.days[0].street, s.days[0].satellite, s.days[0].google],
        [300, 10, 120]);
    expect(s.days[1].satellite, 50);
    expect(s.days.length, 14);
    expect(s.days[4].day, DateTime(2026, 11, 30));
    expect(s.days[4].street, 999);
    expect([s.month.street, s.month.satellite, s.month.google], [300, 60, 120]);
  });
}

/// A 1×1 transparent PNG.
abstract final class TileProviderTestImage {
  static final bytes = Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x06,
    0x00,
    0x00,
    0x00,
    0x1F,
    0x15,
    0xC4,
    0x89,
    0x00,
    0x00,
    0x00,
    0x0A,
    0x49,
    0x44,
    0x41,
    0x54,
    0x78,
    0x9C,
    0x63,
    0x00,
    0x01,
    0x00,
    0x00,
    0x05,
    0x00,
    0x01,
    0x0D,
    0x0A,
    0x2D,
    0xB4,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ]);
}
