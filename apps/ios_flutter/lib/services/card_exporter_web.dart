import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Copies PNG [bytes] to the browser clipboard through the async Clipboard API.
/// Returns false when the browser or the current permissions refuse it.
Future<bool> copyPngToClipboard(Uint8List bytes) async {
  try {
    final web.Blob blob = web.Blob(
      <JSAny>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'image/png'),
    );
    final JSObject items =
        <String, JSAny>{'image/png': blob}.jsify()! as JSObject;
    final web.ClipboardItem item = web.ClipboardItem(items);
    await web.window.navigator.clipboard
        .write(<web.ClipboardItem>[item].toJS)
        .toDart;
    return true;
  } catch (_) {
    return false;
  }
}

/// Triggers a browser download of PNG [bytes] named [fileName].
Future<String?> savePngFile(Uint8List bytes, String fileName) async {
  try {
    final web.Blob blob = web.Blob(
      <JSAny>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'image/png'),
    );
    final String url = web.URL.createObjectURL(blob);
    final web.HTMLAnchorElement anchor =
        web.document.createElement('a') as web.HTMLAnchorElement;
    anchor
      ..href = url
      ..download = fileName
      ..style.display = 'none';
    web.document.body?.appendChild(anchor);
    anchor.click();
    anchor.remove();
    Timer(const Duration(seconds: 5), () => web.URL.revokeObjectURL(url));
    return fileName;
  } catch (_) {
    return null;
  }
}
