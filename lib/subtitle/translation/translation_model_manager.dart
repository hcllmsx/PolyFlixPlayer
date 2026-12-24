/// 本地翻译 GGUF 模型管理：清单、导入与删除。
///
/// 与 Whisper 模型一致，应用**不内置任何下载链接**，模型由用户自行获取后通过
/// 「导入模型」放进 `%LOCALAPPDATA%\PolyFlixPlayer\models\translation\`。
/// 推荐模型：腾讯混元 `Hy-MT3-1.8B-GGUF`（Q8_0 / Q4_K_M，ModelScope 有镜像）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../utils/native_file_helper.dart';

/// 一个已导入的本地翻译模型文件。
class TranslationModelInfo {
  const TranslationModelInfo({
    required this.fileName,
    required this.sizeBytes,
    required this.modified,
    this.architecture,
    this.hasChatTemplate = false,
  });

  final String fileName;
  final int sizeBytes;
  final DateTime modified;

  /// GGUF 里的 `general.architecture`（如 `hunyuan-dense`）。
  final String? architecture;

  /// GGUF 是否自带 `tokenizer.chat_template`（llama-server 需 `--jinja` 才能正确渲染）。
  final bool hasChatTemplate;

  String get sizeLabel {
    const mb = 1024 * 1024;
    if (sizeBytes >= 1024 * mb) {
      return '${(sizeBytes / (1024 * mb)).toStringAsFixed(2)} GB';
    }
    return '${(sizeBytes / mb).round()} MB';
  }

  /// 简洁的展示名（去掉 `.gguf` 后缀）。
  String get displayName {
    final lower = fileName.toLowerCase();
    return lower.endsWith('.gguf')
        ? fileName.substring(0, fileName.length - 5)
        : fileName;
  }
}

/// 导入本地翻译模型的结果。
class TranslationModelImportResult {
  const TranslationModelImportResult({
    required this.success,
    required this.message,
    this.fileName,
  });

  final bool success;
  final String message;
  final String? fileName;
}

/// 本地翻译模型管理器。
class TranslationModelManager {
  TranslationModelManager._();
  static final TranslationModelManager instance = TranslationModelManager._();

  /// 列出已导入的 GGUF 模型（最近导入的在前）。
  Future<List<TranslationModelInfo>> resolveModels() async {
    final dir = Directory(await NativeFileHelper.getTranslationModelDirPath());
    if (!await dir.exists()) return const [];

    final list = <TranslationModelInfo>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      if (!entity.path.toLowerCase().endsWith('.gguf')) continue;
      final stat = await entity.stat();
      list.add(TranslationModelInfo(
        fileName: entity.uri.pathSegments.last,
        sizeBytes: stat.size,
        modified: stat.modified,
      ));
    }
    list.sort((a, b) => b.modified.compareTo(a.modified));
    return list;
  }

  /// 取指定模型的完整路径；只接受纯文件名，避免路径穿越。
  Future<String?> resolveModelPath(String fileName) async {
    final baseName = _baseName(fileName);
    if (baseName.isEmpty ||
        !baseName.toLowerCase().endsWith('.gguf') ||
        baseName.contains('/') ||
        baseName.contains('\\')) {
      return null;
    }
    final path = '${await NativeFileHelper.getTranslationModelDirPath()}'
        '${Platform.pathSeparator}$baseName';
    final file = File(path);
    return await file.exists() ? file.path : null;
  }

  /// 从本地文件导入一个 GGUF 模型。
  ///
  /// 校验文件头为 `GGUF`，并流式复制到模型目录；复制过程通过 [onProgress] 回报字节数。
  Future<TranslationModelImportResult> importModelFile(
    String sourcePath, {
    void Function(int copied, int total)? onProgress,
  }) async {
    try {
      final source = File(sourcePath);
      if (!await source.exists()) {
        return const TranslationModelImportResult(
          success: false,
          message: '文件不存在或无法读取',
        );
      }

      final meta = await _readGgufMetadata(source);
      if (meta == null) {
        return const TranslationModelImportResult(
          success: false,
          message: '这不是有效的 GGUF 模型文件（文件头校验失败）。\n'
              '请下载 Hy-MT3-1.8B-GGUF 等 llama.cpp 格式的 .gguf 文件。',
        );
      }

      final fileName = _baseName(sourcePath);
      final dir = Directory(await NativeFileHelper.getTranslationModelDirPath());
      if (!await dir.exists()) await dir.create(recursive: true);
      final dest = File('${dir.path}${Platform.pathSeparator}$fileName');

      // 用户直接选中模型目录里已有的文件时，不做「先删后复制」，避免把源文件删掉
      if (await dest.exists() &&
          dest.absolute.path.toLowerCase() ==
              source.absolute.path.toLowerCase()) {
        return TranslationModelImportResult(
          success: true,
          message: '$fileName 已在模型目录中，无需重复导入',
          fileName: fileName,
        );
      }
      if (await dest.exists()) await dest.delete();

      final size = await source.length();
      final sink = dest.openWrite();
      var copied = 0;
      await for (final chunk in source.openRead()) {
        sink.add(chunk);
        copied += chunk.length;
        onProgress?.call(copied, size);
      }
      await sink.flush();
      await sink.close();

      final arch = meta['general.architecture'];
      final template = meta['tokenizer.chat_template'];
      final hint = <String>[
        if (arch is String && arch.isNotEmpty) '架构 $arch',
        if (template is String && template.isNotEmpty) '内置对话模板',
      ].join('，');

      return TranslationModelImportResult(
        success: true,
        message: '已导入 $fileName'
            '${hint.isNotEmpty ? '（$hint）' : ''}',
        fileName: fileName,
      );
    } catch (e) {
      return TranslationModelImportResult(
        success: false,
        message: '导入失败：$e',
      );
    }
  }

  /// 删除指定模型文件。
  Future<void> deleteModel(String fileName) async {
    final path = await resolveModelPath(fileName);
    if (path == null) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  String _baseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    return normalized.split('/').lastWhere((s) => s.isNotEmpty, orElse: () => '');
  }

  /// 轻量读取 GGUF 头部元数据，只解析标量键值（跳过大数组）。
  ///
  /// 返回 null 表示不是 GGUF 文件。用于导入时校验与提示架构/对话模板信息，
  /// 不依赖任何第三方包。
  Future<Map<String, Object?>?> _readGgufMetadata(File file) async {
    final raf = await file.open();
    try {
      final magic = await raf.read(4);
      if (magic.length < 4 ||
          magic[0] != 0x47 ||
          magic[1] != 0x47 ||
          magic[2] != 0x55 ||
          magic[3] != 0x46) {
        return null;
      }
      final version = (await _readU32(raf)).$1;
      if (version < 2) return null;
      // tensor_count, kv_count（GGUF v2/v3 均为 uint64）
      await _skip(raf, 8);
      final kvCount = (await _readU64(raf)).$1;
      if (kvCount > 10000) return null;

      final result = <String, Object?>{};
      for (var i = 0; i < kvCount; i++) {
        final key = await _readString(raf);
        final (valueType, ok) = await _readU32(raf);
        if (!ok) break;

        switch (valueType) {
          case 0: // u8
            await _skip(raf, 1);
          case 1: // i8
            await _skip(raf, 1);
          case 2: // u16
            await _skip(raf, 2);
          case 3: // i16
            await _skip(raf, 2);
          case 4: // u32
            await _skip(raf, 4);
          case 5: // i32
            await _skip(raf, 4);
          case 6: // f32
            await _skip(raf, 4);
          case 7: // bool
            final (b, _) = await _readByte(raf);
            result[key] = b != 0;
          case 8: // string
            result[key] = await _readString(raf);
          case 9: // array
            final (elemType, _) = await _readU32(raf);
            final (count, _) = await _readU64(raf);
            if (elemType == 8) {
              for (var j = 0; j < count; j++) {
                final (len, _) = await _readU64(raf);
                await _skip(raf, len);
              }
            } else {
              const fixedSizes = {
                0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4,
                6: 4, 7: 1, 10: 8, 11: 8, 12: 8,
              };
              final elemSize = fixedSizes[elemType];
              if (elemSize == null || count > 100000000) {
                return result; // 未知类型，停止解析但保留已读信息
              }
              await _skip(raf, count * elemSize);
            }
          case 10: // u64
            await _skip(raf, 8);
          case 11: // i64
            await _skip(raf, 8);
          case 12: // f64
            await _skip(raf, 8);
          default:
            return result;
        }
      }
      return result;
    } finally {
      await raf.close();
    }
  }

  Future<void> _skip(RandomAccessFile raf, int bytes) async {
    if (bytes <= 0) return;
    await raf.setPosition((await raf.position()) + bytes);
  }

  Future<(int, bool)> _readByte(RandomAccessFile raf) async {
    final buf = await raf.read(1);
    if (buf.isEmpty) return (0, false);
    return (buf[0], true);
  }

  Future<(int, bool)> _readU32(RandomAccessFile raf) async {
    final buf = await raf.read(4);
    if (buf.length < 4) return (0, false);
    final data = ByteData.sublistView(buf);
    return (data.getUint32(0, Endian.little), true);
  }

  Future<(int, bool)> _readU64(RandomAccessFile raf) async {
    final buf = await raf.read(8);
    if (buf.length < 8) return (0, false);
    final data = ByteData.sublistView(buf);
    return (data.getUint64(0, Endian.little), true);
  }

  Future<String> _readString(RandomAccessFile raf) async {
    final (len, ok) = await _readU64(raf);
    if (!ok || len > 1024 * 1024) return '';
    final buf = await raf.read(len);
    return utf8DecodeSafe(buf);
  }

  /// 只解码合法 UTF-8 片段，避免异常字节导致整次解析失败。
  String utf8DecodeSafe(List<int> bytes) =>
      utf8.decode(bytes, allowMalformed: true);
}
