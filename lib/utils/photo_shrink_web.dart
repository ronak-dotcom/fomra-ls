import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Draws the photo on a canvas at most [maxSide] on its longest side and
/// saves it as JPEG, lowering the quality (then the size) until it fits
/// [maxBytes]. The browser decodes and encodes natively, and applies the
/// camera's EXIF rotation when drawing, so the result is upright.
Future<Uint8List?> shrinkNative(
  Uint8List bytes, {
  required int maxBytes,
  required int maxSide,
}) async {
  final blob = web.Blob([bytes.toJS].toJS);
  final url = web.URL.createObjectURL(blob);
  try {
    final image = web.HTMLImageElement()..src = url;
    await image.decode().toDart;
    final w = image.naturalWidth;
    final h = image.naturalHeight;
    if (w == 0 || h == 0) return null;

    var scale = (maxSide / (w > h ? w : h)).clamp(0.05, 1.0);
    Uint8List? best;
    for (var round = 0; round < 4; round++) {
      final tw = (w * scale).round();
      final th = (h * scale).round();
      final canvas = web.HTMLCanvasElement()
        ..width = tw
        ..height = th;
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
      ctx.drawImage(image, 0, 0, tw, th);
      for (final q in const [0.82, 0.72, 0.62, 0.52, 0.42]) {
        final out = await _jpeg(canvas, q);
        if (out == null) return best;
        best = out;
        if (out.length <= maxBytes) return out;
      }
      scale *= 0.75;
    }
    return best;
  } finally {
    web.URL.revokeObjectURL(url);
  }
}

Future<Uint8List?> _jpeg(web.HTMLCanvasElement canvas, double quality) async {
  final done = Completer<web.Blob?>();
  canvas.toBlob(
    ((web.Blob? b) => done.complete(b)).toJS,
    'image/jpeg',
    quality.toJS,
  );
  final blob = await done.future;
  if (blob == null) return null;
  final buffer = await blob.arrayBuffer().toDart;
  return buffer.toDart.asUint8List();
}
