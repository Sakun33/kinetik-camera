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
    if (path.startsWith('mem://')) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    _memCache[path] = bytes;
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
    final file = File(path);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> deleteFile(String path) async {
    _memCache.remove(path);
    if (path.startsWith('mem://')) return;
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<bool> exists(String path) async {
    if (_memCache.containsKey(path)) return true;
    if (path.startsWith('mem://')) return false;
    return File(path).exists();
  }

  @override
  Future<String> persistFileFromPath(String sourcePath, String targetRelativePath) async {
    if (sourcePath.isEmpty || sourcePath.startsWith('mem://')) return sourcePath;
    final src = File(sourcePath);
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
      return sourcePath;
    }
  }

  @override
  ImageProvider? imageProviderForPath(String path) {
    final cached = _memCache[path];
    if (cached != null) return MemoryImage(cached);
    if (path.startsWith('mem://')) return null;
    final file = File(path);
    if (!file.existsSync()) return null;
    return FileImage(file);
  }
}
