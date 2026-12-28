import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'web_file_picker_stub.dart'
    if (dart.library.js_interop) 'web_file_picker_web.dart' as impl;

const int _kMaxDecodedCacheEntries = 64;
const int _kMaxBase64InputLength = 4500000;
final LinkedHashMap<String, Uint8List> _decodedBase64Cache =
    LinkedHashMap<String, Uint8List>();

class PickedWebFile {
  const PickedWebFile({
    required this.fileName,
    required this.mimeType,
    required this.dataBase64,
    required this.byteLength,
  });

  final String fileName;
  final String mimeType;
  final String dataBase64;
  final int byteLength;

  bool get isPdf => mimeType == 'application/pdf';
}

/// Opens a browser file picker for a student profile photo, center-crops &
/// resizes to 256x256 JPEG, and returns a compact `data:image/jpeg;base64,...`
/// string (~15-35 KB). Returns null if cancelled or on non-web platforms.
Future<String?> pickWebAvatarDataUrl() => impl.pickWebAvatarDataUrl();

/// Opens a browser file picker for a bulletin attachment (PDF or JPEG only, max
/// 3 MB). Throws [FormatException] with a clear message if too large or
/// unsupported; returns null if cancelled or on non-web platforms.
Future<PickedWebFile?> pickWebBulletinAttachment({
  int maxBytes = 3 * 1024 * 1024,
}) => impl.pickWebBulletinAttachment(maxBytes: maxBytes);

/// Safely decodes a `data:image/...;base64,...` URI or raw base64 string into
/// bytes with a bounded LRU cache so repeated `build()` calls avoid redundant
/// synchronous decoding and image flicker. Returns null on invalid input.
Uint8List? decodeBase64OrDataUrl(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.length > _kMaxBase64InputLength) return null;

  final cached = _decodedBase64Cache.remove(trimmed);
  if (cached != null) {
    _decodedBase64Cache[trimmed] = cached;
    return cached;
  }

  try {
    final commaIdx = trimmed.indexOf(',');
    final b64 = trimmed.startsWith('data:') && commaIdx > 0
        ? trimmed.substring(commaIdx + 1)
        : trimmed;
    final bytes = base64Decode(b64);
    if (bytes.isEmpty) return null;
    if (_decodedBase64Cache.length >= _kMaxDecodedCacheEntries) {
      _decodedBase64Cache.remove(_decodedBase64Cache.keys.first);
    }
    _decodedBase64Cache[trimmed] = bytes;
    return bytes;
  } catch (_) {
    return null;
  }
}
