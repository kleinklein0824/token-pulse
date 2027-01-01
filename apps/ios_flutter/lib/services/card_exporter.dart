import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card_exporter_stub.dart'
    if (dart.library.io) 'card_exporter_io.dart'
    if (dart.library.js_interop) 'card_exporter_web.dart'
    as platform;

/// Captures the lifted usage card as a high-resolution PNG and hands it to the
/// platform layer for copying to the clipboard or saving as a file.
class CardExporter {
  const CardExporter();

  /// Renders the [RepaintBoundary] behind [boundaryKey] into PNG bytes.
  ///
  /// [pixelRatio] defaults to 3.0 so the exported receipt stays crisp on high
  /// density screens.
  Future<Uint8List> capturePng(
    GlobalKey boundaryKey, {
    double pixelRatio = 3.0,
  }) async {
    final RenderObject? object = boundaryKey.currentContext?.findRenderObject();
    if (object is! RenderRepaintBoundary) {
      throw StateError('找不到可导出的用量卡片');
    }
    final ui.Image image = await object.toImage(pixelRatio: pixelRatio);
    try {
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (data == null) throw StateError('卡片图片编码失败');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  }

  /// Copies [bytes] to the system clipboard as an image. Returns false when the
  /// platform does not allow image clipboard access.
  Future<bool> copyPng(Uint8List bytes) => platform.copyPngToClipboard(bytes);

  /// Saves [bytes] as a PNG named [fileName]. Returns the saved path (desktop)
  /// or file name (web), or null when saving failed.
  Future<String?> downloadPng(Uint8List bytes, String fileName) =>
      platform.savePngFile(bytes, fileName);
}

/// Overridable in tests with a fake exporter.
final cardExporterProvider = Provider<CardExporter>(
  (ref) => const CardExporter(),
);
