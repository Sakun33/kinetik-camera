import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'file_store_io.dart' if (dart.library.js_interop) 'file_store_web.dart';

abstract class FileStore {
  static FileStore get instance => getFileStoreInstance();

  Future<String> getAppDirPath();
  Future<String> writeBytes(String relativeOrAbsPath, Uint8List bytes);
  Future<Uint8List?> readBytes(String path);
  Future<String> writeText(String relativeOrAbsPath, String text);
  Future<String?> readText(String path);
  Future<void> deleteFile(String path);
  Future<bool> exists(String path);
  Future<String> persistFileFromPath(String sourcePath, String targetRelativePath);
  ImageProvider? imageProviderForPath(String path);
}
