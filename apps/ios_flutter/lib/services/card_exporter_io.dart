import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Copies PNG [bytes] to the desktop clipboard.
///
/// Windows uses the WinForms clipboard through PowerShell, macOS uses
/// AppleScript and Linux pipes the PNG into xclip. Every failure is swallowed
/// and reported as false so the UI can fall back to the download action.
Future<bool> copyPngToClipboard(Uint8List bytes) async {
  Directory? tempDir;
  try {
    tempDir = await Directory.systemTemp.createTemp('tokenpulse-copy-');
    final File tempFile = File(
      '${tempDir.path}${Platform.pathSeparator}card.png',
    );
    await tempFile.writeAsBytes(bytes, flush: true);
    if (Platform.isWindows) {
      final String escaped = tempFile.path.replaceAll("'", "''");
      final String script =
          "Add-Type -AssemblyName System.Windows.Forms; "
          "Add-Type -AssemblyName System.Drawing; "
          "\$img=[System.Drawing.Image]::FromFile('$escaped'); "
          "[System.Windows.Forms.Clipboard]::SetImage(\$img); "
          "\$img.Dispose()";
      final ProcessResult result = await Process.run('powershell.exe', <String>[
        '-NoProfile',
        '-NonInteractive',
        '-STA',
        '-EncodedCommand',
        _utf16leBase64(script),
      ]);
      return result.exitCode == 0;
    }
    if (Platform.isMacOS) {
      final ProcessResult result = await Process.run('osascript', <String>[
        '-e',
        'set the clipboard to (read (POSIX file "${tempFile.path}") as «class PNGf»)',
      ]);
      return result.exitCode == 0;
    }
    if (Platform.isLinux) {
      final ProcessResult result = await Process.run('xclip', <String>[
        '-selection',
        'clipboard',
        '-t',
        'image/png',
        '-i',
        tempFile.path,
      ]);
      return result.exitCode == 0;
    }
    return false;
  } catch (_) {
    return false;
  } finally {
    try {
      await tempDir?.delete(recursive: true);
    } catch (_) {
      // Best effort cleanup.
    }
  }
}

/// Saves PNG [bytes] into the user's Downloads folder, avoiding overwrites by
/// appending a numeric suffix. Returns the saved path or null on failure.
Future<String?> savePngFile(Uint8List bytes, String fileName) async {
  try {
    final Directory? dir = _downloadsDirectory();
    if (dir == null) return null;
    await dir.create(recursive: true);
    final String safe = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    File file = File('${dir.path}${Platform.pathSeparator}$safe');
    if (await file.exists()) {
      final int dot = safe.lastIndexOf('.');
      final String stem = dot > 0 ? safe.substring(0, dot) : safe;
      final String ext = dot > 0 ? safe.substring(dot) : '';
      for (int i = 2; i < 1000; i++) {
        final File candidate = File(
          '${dir.path}${Platform.pathSeparator}$stem ($i)$ext',
        );
        if (!await candidate.exists()) {
          file = candidate;
          break;
        }
      }
    }
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  } catch (_) {
    return null;
  }
}

Directory? _downloadsDirectory() {
  final Map<String, String> env = Platform.environment;
  if (Platform.isWindows) {
    final String? profile = env['USERPROFILE'];
    if (profile != null && profile.isNotEmpty) {
      return Directory('$profile\\Downloads');
    }
  } else if (Platform.isMacOS || Platform.isLinux) {
    final String? home = env['HOME'];
    if (home != null && home.isNotEmpty) return Directory('$home/Downloads');
  }
  return null;
}

String _utf16leBase64(String input) {
  final List<int> bytes = <int>[];
  for (final int unit in input.codeUnits) {
    bytes
      ..add(unit & 0xFF)
      ..add((unit >> 8) & 0xFF);
  }
  return base64Encode(bytes);
}
