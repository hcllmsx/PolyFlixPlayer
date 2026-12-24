/// 本地翻译引擎包（llama.cpp 官方预编译二进制）的定位与导入。
///
/// 与 Whisper 的「引擎包」模式一致：把 llama.cpp 官方 Windows 预编译 zip
/// （含 `llama-server.exe` 与 `ggml-*.dll`）解压到
/// `%LOCALAPPDATA%\PolyFlixPlayer\engine\translation\` 即可。
/// 应用启动时按需拉起 `llama-server.exe`，无需用户手动敲命令行。
///
/// 目录约定：
///   engine\translation\cpu\llama-server.exe      纯 CPU 包（约 26 MB）
///   engine\translation\vulkan\llama-server.exe   Vulkan GPU 包（约 30 MB）
///   engine\translation\cuda\llama-server.exe     CUDA GPU 包（约 220~370 MB）
///
/// 开发期可用环境变量 `POLYFLIX_LLAMA_ENGINE_DIR` 覆盖引擎目录。
library;

import 'dart:async';
import 'dart:io';

import '../engine_pack.dart';

/// 本地翻译引擎包类型。
enum LlamaEngineKind {
  cpu,
  cuda,
  vulkan;

  String get label => switch (this) {
        LlamaEngineKind.cpu => 'CPU',
        LlamaEngineKind.cuda => 'CUDA',
        LlamaEngineKind.vulkan => 'Vulkan',
      };

  String get dirName => name;
}

/// 一个可用的 llama-server 引擎包。
class LlamaEnginePack {
  const LlamaEnginePack({
    required this.exePath,
    required this.dirPath,
    required this.kind,
  });

  final String exePath;
  final String dirPath;
  final LlamaEngineKind kind;

  String get displayName => '${kind.label} 翻译引擎包';

  bool get supportsGpu => kind != LlamaEngineKind.cpu;
}

/// 导入本地翻译引擎包的结果。
class LlamaEngineImportResult {
  const LlamaEngineImportResult({
    required this.success,
    required this.message,
    this.pack,
  });

  final bool success;
  final String message;
  final LlamaEnginePack? pack;
}

/// 本地翻译引擎包管理器。
class LlamaEnginePackManager {
  LlamaEnginePackManager._();
  static final LlamaEnginePackManager instance = LlamaEnginePackManager._();

  static const int _maxScanDepth = 3;

  /// 引擎包根目录。
  Directory engineRootDir() {
    final override = Platform.environment['POLYFLIX_LLAMA_ENGINE_DIR'];
    if (override != null && override.trim().isNotEmpty) {
      return Directory(override.trim());
    }
    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData != null && localAppData.isNotEmpty) {
        return Directory(
          '$localAppData${Platform.pathSeparator}PolyFlixPlayer'
          '${Platform.pathSeparator}engine${Platform.pathSeparator}translation',
        );
      }
    }
    return Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}PolyFlixPlayer'
      '${Platform.pathSeparator}engine${Platform.pathSeparator}translation',
    );
  }

  /// 扫描所有已安装的 llama-server 引擎包。
  Future<List<LlamaEnginePack>> resolveAll() async {
    final root = engineRootDir();
    if (!root.existsSync()) return const [];

    final packs = <LlamaEnginePack>[];
    final seen = <String>{};
    for (final exe in _findExecutables(root, 'llama-server.exe')) {
      final dir = File(exe).parent;
      final key = dir.path.toLowerCase();
      if (!seen.add(key)) continue;
      packs.add(LlamaEnginePack(
        exePath: exe,
        dirPath: dir.path,
        kind: _detectKind(dir),
      ));
    }
    return packs;
  }

  /// 按 GPU 能力挑选引擎包：CUDA > Vulkan > CPU。
  Future<LlamaEnginePack?> resolvePreferred({bool allowGpu = true}) async {
    final packs = await resolveAll();
    if (packs.isEmpty) return null;
    if (allowGpu) {
      for (final kind in [LlamaEngineKind.cuda, LlamaEngineKind.vulkan]) {
        final hit = packs.where((p) => p.kind == kind).firstOrNull;
        if (hit != null) return hit;
      }
    }
    return packs.where((p) => p.kind == LlamaEngineKind.cpu).firstOrNull ??
        packs.first;
  }

  /// 从 llama.cpp 官方 Windows 预编译 zip 导入引擎包。
  ///
  /// 同类型已存在时直接替换（导入前调用方应先停掉正在运行的翻译服务）。
  Future<LlamaEngineImportResult> importFromZip(
    String zipPath, {
    void Function(int writtenBytes)? onProgress,
  }) async {
    final root = engineRootDir();
    final sep = Platform.pathSeparator;
    final staging = Directory(
      '${root.path}$sep.importing-${DateTime.now().millisecondsSinceEpoch}',
    );

    void cleanup() {
      try {
        if (staging.existsSync()) staging.deleteSync(recursive: true);
      } catch (_) {}
    }

    try {
      final zip = File(zipPath);
      if (!zip.existsSync()) {
        return const LlamaEngineImportResult(
          success: false,
          message: '文件不存在或无法读取',
        );
      }
      if (!zipPath.toLowerCase().endsWith('.zip')) {
        return const LlamaEngineImportResult(
          success: false,
          message: '请选择 llama.cpp 官方发布的 Windows zip 引擎包',
        );
      }

      final entries = await EnginePackManager.listZipEntries(zipPath);
      if (entries != null &&
          !entries.any((e) => e.toLowerCase().endsWith('llama-server.exe'))) {
        return const LlamaEngineImportResult(
          success: false,
          message: '压缩包内没有 llama-server.exe，不像是 llama.cpp 的引擎包',
        );
      }

      root.createSync(recursive: true);
      staging.createSync(recursive: true);
      final error = await EnginePackManager.extractZip(
        zipPath,
        staging.path,
        onProgress,
      );
      if (error != null) {
        cleanup();
        return LlamaEngineImportResult(
          success: false,
          message: '解压失败：$error',
        );
      }

      final exeList = _findExecutables(staging, 'llama-server.exe');
      if (exeList.isEmpty) {
        cleanup();
        return const LlamaEngineImportResult(
          success: false,
          message: '压缩包内没有 llama-server.exe，不像是 llama.cpp 的引擎包',
        );
      }

      final kind = _detectKind(File(exeList.first).parent);
      final target = Directory('${root.path}$sep${kind.dirName}');
      try {
        if (target.existsSync()) target.deleteSync(recursive: true);
      } catch (e) {
        cleanup();
        return LlamaEngineImportResult(
          success: false,
          message: '替换旧引擎包失败（可能正在运行，请先停止翻译）：$e',
        );
      }

      try {
        staging.renameSync(target.path);
      } catch (_) {
        _copyDirectorySync(staging, target);
        cleanup();
      }

      final packs = await resolveAll();
      final matched = packs
          .where((p) => p.dirPath.toLowerCase() == target.path.toLowerCase())
          .firstOrNull;
      return LlamaEngineImportResult(
        success: true,
        message: '已导入 ${kind.label} 翻译引擎包',
        pack: matched,
      );
    } catch (e) {
      cleanup();
      return LlamaEngineImportResult(success: false, message: '导入失败：$e');
    }
  }

  LlamaEngineKind _detectKind(Directory dir) {
    var hasVulkan = false;
    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.path.toLowerCase();
        if (!name.contains('ggml-')) continue;
        if (name.contains('cuda')) return LlamaEngineKind.cuda;
        if (name.contains('vulkan')) hasVulkan = true;
      }
    } catch (_) {}
    return hasVulkan ? LlamaEngineKind.vulkan : LlamaEngineKind.cpu;
  }

  List<String> _findExecutables(Directory root, String fileName) {
    final result = <String>[];
    final queue = <(Directory, int)>[(root, 0)];
    while (queue.isNotEmpty) {
      final (dir, depth) = queue.removeAt(0);
      final direct = File('${dir.path}${Platform.pathSeparator}$fileName');
      if (direct.existsSync()) result.add(direct.path);
      if (depth >= _maxScanDepth) continue;
      try {
        for (final entity in dir.listSync(followLinks: false)) {
          if (entity is Directory) queue.add((entity, depth + 1));
        }
      } catch (_) {}
    }
    return result;
  }

  void _copyDirectorySync(Directory from, Directory to) {
    to.createSync(recursive: true);
    for (final entity in from.listSync(recursive: true, followLinks: false)) {
      final relative = entity.path.substring(from.path.length + 1);
      final target = '${to.path}${Platform.pathSeparator}$relative';
      if (entity is Directory) {
        Directory(target).createSync(recursive: true);
      } else if (entity is File) {
        Directory(File(target).parent.path).createSync(recursive: true);
        entity.copySync(target);
      }
    }
  }
}
