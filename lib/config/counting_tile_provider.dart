import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_cancellable_tile_provider/flutter_map_cancellable_tile_provider.dart';

import '../services/map_tile_usage.dart';

/// The app's tile provider: the cancellable network provider (off-screen
/// tiles are cancelled so visible ones load first), counting each tile it
/// actually loads into [MapTileUsage]. A tile already in the app's image
/// cache is not loaded again and not counted.
final class CountingTileProvider extends CancellableNetworkTileProvider {
  CountingTileProvider({super.headers});

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) =>
      CountedImage(
        super.getImageWithCancelLoadingSupport(
            coordinates, options, cancelLoading),
        getTileUrl(coordinates, options),
      );
}

/// Wraps an image so that loading it (a cache miss) counts its tile. The
/// cache key stays the wrapped image's own, so caching works as before.
class CountedImage<T extends Object> extends ImageProvider<T> {
  final ImageProvider<T> inner;
  final String url;

  const CountedImage(this.inner, this.url);

  @override
  Future<T> obtainKey(ImageConfiguration configuration) =>
      inner.obtainKey(configuration);

  @override
  ImageStreamCompleter loadImage(T key, ImageDecoderCallback decode) {
    MapTileUsage.instance.record(url);
    return inner.loadImage(key, decode);
  }
}
