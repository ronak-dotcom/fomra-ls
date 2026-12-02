import 'dart:typed_data';

/// Not in a browser: no native shrinker; the caller uses the Dart one.
Future<Uint8List?> shrinkNative(
  Uint8List bytes, {
  required int maxBytes,
  required int maxSide,
}) async =>
    null;
