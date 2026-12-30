import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One status media item, whether it lives in WhatsApp's .Statuses folder
/// (a SAF tree document URI) or in Downloads/WaStash (a MediaStore URI).
class StatusFile {
  final String uri;
  final String name;
  final String? mimeType;
  final int lastModified;

  const StatusFile({
    required this.uri,
    required this.name,
    this.mimeType,
    this.lastModified = 0,
  });

  factory StatusFile.fromMap(Map<dynamic, dynamic> map) => StatusFile(
    uri: map['uri'] as String,
    name: (map['name'] as String?) ?? 'status',
    mimeType: map['mimeType'] as String?,
    lastModified: (map['lastModified'] as num?)?.toInt() ?? 0,
  );

  bool get isVideo =>
      (mimeType?.startsWith('video/') ?? false) ||
      StatusRepository.isVideoName(name);

  bool get isImage => !isVideo;
}

class StatusRepository {
  static const _channel = MethodChannel(
    'io.github.mrmdrx.wastash/status_files',
  );
  static const _statusesUriKey = 'statuses_uri';

  /// Notifies listeners (e.g. the status page) when the selected folder
  /// changes from elsewhere, such as Settings.
  static final ValueNotifier<String?> folderUriNotifier =
      ValueNotifier<String?>(null);

  static const _thumbnailCacheLimit = 80;
  static final Map<String, Future<Uint8List?>> _thumbnailCache = {};

  static Future<String?> getStatusFolderUri() async {
    final prefs = await SharedPreferences.getInstance();
    final uri = prefs.getString(_statusesUriKey);
    folderUriNotifier.value = uri;
    return uri;
  }

  static Future<void> _saveStatusFolderUri(String uri) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_statusesUriKey, uri);
    folderUriNotifier.value = uri;
    _thumbnailCache.clear();
  }

  /// Opens the SAF folder picker seeded at the WhatsApp (or WhatsApp
  /// Business) .Statuses folder. Throws [PlatformException] on cancel,
  /// wrong folder, or denied access so the UI can tell the user.
  static Future<void> requestStatusAccess({bool business = false}) async {
    if (!Platform.isAndroid) return;
    final result = await _channel.invokeMethod<String>(
      'requestStatusFolderAccess',
      {'business': business},
    );
    if (result == null) {
      throw PlatformException(
        code: 'ACCESS_ERROR',
        message: 'No folder was returned',
      );
    }
    await _saveStatusFolderUri(result);
  }

  static Future<bool> hasStatusFolderAccess() async {
    final uri = await getStatusFolderUri();
    if (uri == null) return false;
    if (!Platform.isAndroid) return false;
    return await _channel.invokeMethod<bool>('hasStatusFolderAccess', {
          'uri': uri,
        }) ??
        false;
  }

  /// Throws on access/IO failure instead of silently returning an empty
  /// list, so "permission revoked" never looks like "no statuses".
  static Future<List<StatusFile>> getStatusFiles() async {
    final uri = await getStatusFolderUri();
    if (uri == null) return [];
    final files = await _channel.invokeMethod<List>('getStatusFiles', {
      'uri': uri,
    });
    return _parseFiles(files);
  }

  static Future<List<StatusFile>> getSavedStatusFiles() async {
    final files = await _channel.invokeMethod<List>('getSavedStatusFiles');
    return _parseFiles(files);
  }

  static List<StatusFile> _parseFiles(List? files) {
    if (files == null) return [];
    return files
        .whereType<Map>()
        .map(StatusFile.fromMap)
        .toList(growable: false);
  }

  static Future<Uint8List> getFileBytes(String uri) async {
    final bytes = await _channel.invokeMethod<Uint8List>('getFileBytes', {
      'uri': uri,
    });
    if (bytes == null || bytes.isEmpty) {
      throw StateError('File is empty or could not be read');
    }
    return bytes;
  }

  /// Small JPEG thumbnail generated natively (sampled image decode or a
  /// video frame), cached so grid rebuilds don't re-read whole files.
  static Future<Uint8List?> getThumbnail(StatusFile file) {
    final cached = _thumbnailCache.remove(file.uri);
    if (cached != null) {
      _thumbnailCache[file.uri] = cached;
      return cached;
    }
    final future = _channel
        .invokeMethod<Uint8List>('getThumbnail', {
          'uri': file.uri,
          'name': file.name,
        })
        .catchError((_) => null);
    _thumbnailCache[file.uri] = future;
    if (_thumbnailCache.length > _thumbnailCacheLimit) {
      _thumbnailCache.remove(_thumbnailCache.keys.first);
    }
    return future;
  }

  static Future<void> saveFile(StatusFile file) async {
    final success = await _channel.invokeMethod<bool>('saveFile', {
      'uri': file.uri,
      'fileName': file.name,
      'mimeType': file.mimeType,
    });
    if (success != true) {
      throw StateError('Saving failed');
    }
  }

  static Future<void> deleteFile(StatusFile file) async {
    final success = await _channel.invokeMethod<bool>('deleteFile', {
      'uri': file.uri,
    });
    _thumbnailCache.remove(file.uri);
    if (success != true) {
      throw StateError('Deleting failed');
    }
  }

  static bool isImageName(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif');
  }

  static bool isVideoName(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.avi') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.3gp');
  }
}
