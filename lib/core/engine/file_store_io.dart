import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'file_store.dart';

FileStore getFileStoreInstance() => _IoFileStore.instance;

class _IoFileStore implements FileStore {
  _IoFileStore._();
  static final _IoFileStore instance = _IoFileStore._();

  final Map<String, Uint8List> _memCache = {};
  String? _cachedDirPath;

  @override
  Future<String> getAppDirPath() async {
    if (_cachedDirPath != null) return _cachedDirPath!;
    try {
      final dir = await getApplicationDocumentsDirectory();
      _cachedDirPath = '${dir.path}/kinetik_camera';
    } catch (_) {
      _cachedDirPath = '${Directory.systemTemp.path}/kinetik_camera';
    }
    final target = Directory(_cachedDirPath!);
    if (!await target.exists()) {
      await target.create(recursive: true);
    }
    return _cachedDirPath!;
  }

  String? _relativeSubpath(String path) {
    const marker = '/kinetik_camera/';
    final idx = path.indexOf(marker);
    if (idx >= 0) {
      final rel = path.substring(idx + marker.length);
      if (rel.isNotEmpty) return rel;
    }
    if (!path.startsWith('/') && !path.contains(':\\')) {
      return path;
    }
    return null;
  }

  String _remapPathSync(String path) {
    if (path.isEmpty || path.startsWith('mem://')) return path;
    if (File(path).existsSync()) return path;
    final root = _cachedDirPath;
    if (root == null) return path;
    final rel = _relativeSubpath(path);
    return rel != null ? '$root/$rel' : path;
  }

  Future<String> _remapPath(String path) async {
    if (path.isEmpty || path.startsWith('mem://')) return path;
    if (File(path).existsSync()) return path;
    final rel = _relativeSubpath(path);
    if (rel == null) return path;
    final root = await getAppDirPath();
    return '$root/$rel';
  }

  Future<String> _resolve(String path) async {
    if (path.startsWith('/') || path.contains(':\\')) {
      final parent = File(path).parent;
      if (!await parent.exists()) {
        await parent.create(recursive: true);
      }
      return path;
    }
    final root = await getAppDirPath();
    final full = '$root/$path';
    final parent = File(full).parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    return full;
  }

  @override
  Future<String> writeBytes(String relativeOrAbsPath, Uint8List bytes) async {
    if (relativeOrAbsPath.startsWith('mem://')) {
      _memCache[relativeOrAbsPath] = bytes;
      return relativeOrAbsPath;
    }
    final full = await _resolve(relativeOrAbsPath);
    try {
      await File(full).writeAsBytes(bytes, flush: true);
      _memCache[full] = bytes;
      return full;
    } catch (_) {
      final memKey = 'mem://$relativeOrAbsPath';
      _memCache[memKey] = bytes;
      return memKey;
    }
  }

  @override
  Future<Uint8List?> readBytes(String path) async {
    if (_memCache.containsKey(path)) return _memCache[path];
    if (path.isEmpty || path.startsWith('mem://')) return null;
    final resolved = await _remapPath(path);
    if (_memCache.containsKey(resolved)) return _memCache[resolved];
    final file = File(resolved);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    _memCache[resolved] = bytes;
    return bytes;
  }

  @override
  Future<String> writeText(String relativeOrAbsPath, String text) async {
    final full = await _resolve(relativeOrAbsPath);
    await File(full).writeAsString(text, flush: true);
    return full;
  }

  @override
  Future<String?> readText(String path) async {
    if (path.isEmpty || path.startsWith('mem://')) return null;
    final resolved = await _remapPath(path);
    final file = File(resolved);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> deleteFile(String path) async {
    _memCache.remove(path);
    if (path.isEmpty || path.startsWith('mem://')) return;
    final resolved = await _remapPath(path);
    _memCache.remove(resolved);
    final file = File(resolved);
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<bool> exists(String path) async {
    if (_memCache.containsKey(path)) return true;
    if (path.isEmpty || path.startsWith('mem://')) return false;
    final resolved = await _remapPath(path);
    if (_memCache.containsKey(resolved)) return true;
    return File(resolved).exists();
  }

  @override
  Future<String> persistFileFromPath(String sourcePath, String targetRelativePath) async {
    if (sourcePath.isEmpty || sourcePath.startsWith('mem://')) return sourcePath;
    final resolvedSrc = await _remapPath(sourcePath);
    final src = File(resolvedSrc);
    if (!await src.exists()) return sourcePath;
    final destPath = await _resolve(targetRelativePath);
    if (src.path == destPath) return destPath;
    try {
      await src.copy(destPath);
      try {
        await src.delete();
      } catch (_) {}
      return destPath;
    } catch (_) {
      return resolvedSrc;
    }
  }

  @override
  ImageProvider? imageProviderForPath(String path) {
    final cached = _memCache[path];
    if (cached != null) return MemoryImage(cached);
    if (path.isEmpty || path.startsWith('mem://')) return null;
    final resolved = _remapPathSync(path);
    final cachedResolved = _memCache[resolved];
    if (cachedResolved != null) return MemoryImage(cachedResolved);
    final file = File(resolved);
    if (!file.existsSync()) return null;
    return FileImage(file);
  }
}
