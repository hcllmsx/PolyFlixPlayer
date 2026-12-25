/// 本地翻译引擎包（llama.cpp 官方预编译二进制）的定位与导入。
///
/// 与 Whisper 的「引擎包」模式一致：
///  - Windows：把 llama.cpp 官方预编译 zip（含 `llama-server.exe` 与 `ggml-*.dll`）
///    解压到 `%LOCALAPPDATA%\PolyFlixPlayer\engine\translation\` 即可，应用启动时
///    按需拉起 `llama-server.exe`，无需用户手动敲命令行；
///  - Android（64 位 ARM、Android 9+）：官方 `llama-bXXXXX-bin-android-arm64.tar.gz`
///    里的 `llama-server` 与相关 `.so`（已 strip）作为 jniLibs 随 APK 分发，安装后
///    位于 `nativeLibraryDir`（Android 10+ 只允许执行这个目录下的二进制）。
///    因此 Android 端无需导入引擎包，用户只需导入 GGUF 模型。
///
/// Windows 目录约定：
///   engine\translation\cpu\llama-server.exe      纯 CPU 包（约 26 MB）
///   engine\translation\vulkan\llama-server.exe   Vulkan GPU 包（约 30 MB）
///   engine\translation\cuda\llama-server.exe     CUDA GPU 包（约 220~370 MB）
///
/// Android 的 `llama-server` 在 jniLibs 里必须命名为 `libllama_server.so`，
/// 依赖库（libllama.so / libggml.so / libggml-cpu-android_*.so 等）同目录分发。
///
/// 开发期可用环境变量 `POLYFLIX_LLAMA_ENGINE_DIR` 覆盖引擎目录。
library;

import 'dart:async';
import 'dart:io';

import '../../utils/native_file_helper.dart';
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
    this.bundled = false,
  });

  final String exePath;
  final String dirPath;
  final LlamaEngineKind kind;

  /// 是否为随 APK 内置的引擎（Android 端，位于 nativeLibraryDir）。
  final bool bundled;

  String get displayName => bundled ? '内置 ARM64 翻译引擎' : '${kind.label} 翻译引擎包';

  bool get supportsGpu => !bundled && kind != LlamaEngineKind.cpu;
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

  /// Android 内置引擎的可执行文件名（由 llama.cpp 官方 `llama-server` 改名而来）。
  static const String androidBundledExeName = 'libllama_server.so';

  /// llama.cpp 官方 Android 预编译包按 API 28 构建，低版本系统无法加载。
  static const int androidBundledMinSdk = 28;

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

  /// 扫描所有可用的 llama-server 引擎包。
  ///
  /// Android：返回 APK 内置的 ARM64 引擎（不存在或系统低于 Android 9 时为空）；
  /// Windows：扫描已导入的官方预编译引擎包。
  Future<List<LlamaEnginePack>> resolveAll() async {
    if (Platform.isAndroid) {
      final bundled = await _resolveBundledAndroidPack();
      return bundled == null ? const [] : [bundled];
    }

    final root = engineRootDir();
    if (!root.existsSync()) return const [];

    final packs = <LlamaEnginePack>[];
    final seen = <String>{};
    for (final exe in _findExecutables(root, 'llama-server.exe')) {
      final dir = File(exe).parent;
      final key = dir.path.toLowerCase();
      if (!seen.add(key)) continue;
      packs.add(
        LlamaEnginePack(
          exePath: exe,
          dirPath: dir.path,
          kind: _detectKind(dir),
        ),
      );
    }
    return packs;
  }

  /// 定位 Android 随 APK 内置的翻译引擎；不可用时返回 null。
  Future<LlamaEnginePack?> _resolveBundledAndroidPack() async {
    if (!Platform.isAndroid) return null;
    final info = await NativeFileHelper.bundledEngineInfo();
    if (info == null) return null;
    final sdkInt = info['sdkInt'];
    if (sdkInt is! int || sdkInt < androidBundledMinSdk) return null;
    final dir = info['nativeLibraryDir'];
    if (dir is! String || dir.isEmpty) return null;
    final exePath = '$dir${Platform.pathSeparator}$androidBundledExeName';
    if (!File(exePath).existsSync()) return null;
    return LlamaEnginePack(
      exePath: exePath,
      dirPath: dir,
      kind: LlamaEngineKind.cpu,
      bundled: true,
    );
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
    if (!Platform.isWindows) {
      return const LlamaEngineImportResult(
        success: false,
        message: 'Android 端已内置 ARM64 翻译引擎，无需导入引擎包；导入 GGUF 模型即可使用',
      );
    }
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
        return LlamaEngineImportResult(success: false, message: '解压失败：$error');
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
