import 'dart:typed_data';

import 'image_compressor.dart';
import 'photo_shrink_stub.dart'
    if (dart.library.js_interop) 'photo_shrink_web.dart' as impl;

/// Shrinks a photo to a JPEG of at most [maxBytes], longest side at most
/// [maxSide].
///
/// In the browser this uses the browser's own image engine (canvas), which
/// is native and takes a fraction of a second. The pure-Dart compressor it
/// replaces there ran on the screen's thread and froze phones for half a
/// minute or more per camera photo. A JPEG already within [maxBytes] is
/// returned as is, so a photo is never squeezed twice.
Future<Uint8List> shrinkPhoto(
  Uint8List bytes, {
  int maxBytes = ImageCompressor.maxBytes,
  int maxSide = 1920,
}) async {
  if (isSmallJpeg(bytes, maxBytes)) return bytes;
  try {
    final out = await impl.shrinkNative(bytes, maxBytes: maxBytes, maxSide: maxSide);
    if (out != null && out.isNotEmpty) return out;
  } catch (_) {
    // Fall back to the Dart compressor below.
  }
  return ImageCompressor.compressImage(bytes, maxTargetBytes: maxBytes);
}

/// A JPEG (FF D8 FF) no bigger than [maxBytes].
bool isSmallJpeg(Uint8List bytes, int maxBytes) =>
    bytes.length >= 3 &&
    bytes.length <= maxBytes &&
    bytes[0] == 0xFF &&
    bytes[1] == 0xD8 &&
    bytes[2] == 0xFF;
