import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'file_store.dart';

FileStore getFileStoreInstance() => _WebFileStore.instance;

class _WebFileStore implements FileStore {
  _WebFileStore._();
  static final _WebFileStore instance = _WebFileStore._();

  final Map<String, Uint8List> _bytesStore = {};

  @override
  Future<String> getAppDirPath() async => 'mem://kinetik_camera';

  String _key(String p) => p.startsWith('mem://') ? p : 'mem://kinetik_camera/$p';

  @override
  Future<String> writeBytes(String relativeOrAbsPath, Uint8List bytes) async {
    final key = _key(relativeOrAbsPath);
    _bytesStore[key] = bytes;
    return key;
  }

  @override
  Future<Uint8List?> readBytes(String path) async => _bytesStore[path] ?? _bytesStore[_key(path)];

  @override
  Future<String> writeText(String relativeOrAbsPath, String text) async {
    final key = _key(relativeOrAbsPath);
    _bytesStore[key] = Uint8List.fromList(utf8.encode(text));
    return key;
  }

  @override
  Future<String?> readText(String path) async {
    final bytes = await readBytes(path);
    if (bytes == null) return null;
    return utf8.decode(bytes);
  }

  @override
  Future<void> deleteFile(String path) async {
    _bytesStore.remove(path);
    _bytesStore.remove(_key(path));
  }

  @override
  Future<bool> exists(String path) async =>
      _bytesStore.containsKey(path) || _bytesStore.containsKey(_key(path));

  @override
  Future<String> persistFileFromPath(String sourcePath, String targetRelativePath) async {
    final bytes = await readBytes(sourcePath);
    if (bytes == null) return sourcePath;
    final dest = await writeBytes(targetRelativePath, bytes);
    if (dest != sourcePath) {
      await deleteFile(sourcePath);
    }
    return dest;
  }

  @override
  ImageProvider? imageProviderForPath(String path) {
    final bytes = _bytesStore[path] ?? _bytesStore[_key(path)];
    if (bytes == null) return null;
    return MemoryImage(bytes);
  }
}
