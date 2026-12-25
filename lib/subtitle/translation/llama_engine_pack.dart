/// 本地翻译引擎包（llama.cpp 官方预编译二进制）的定位与导入。
///
/// 与 Whisper 的「引擎包」模式一致：
///  - Windows：应用安装目录自带内置 CPU 引擎（官方 `win-cpu-x64` 包的
///    `llama-server.exe`、必需 DLL 与各档 CPU 后端，位于
///    `<应用目录>\data\engine\translation\cpu\`），导入 GGUF 模型即可自动拉起；
///    用户仍可导入官方 zip（含 `llama-server.exe` 与 `ggml-*.dll`）到
///    `%LOCALAPPDATA%\PolyFlixPlayer\engine\translation\` 获得 CUDA / Vulkan 加速；
///  - Android（64 位 ARM、Android 9+）：官方 `llama-bXXXXX-bin-android-arm64.tar.gz`
///    里的 `llama-server` 与相关 `.so`（已 strip）作为 jniLibs 随 APK 分发，安装后
///    位于 `nativeLibraryDir`（Android 10+ 只允许执行这个目录下的二进制）。
///    因此 Android 端无需导入引擎包，用户只需导入 GGUF 模型。
///
/// Windows 用户导入目录约定：
///   engine\translation\cpu\llama-server.exe      纯 CPU 包（约 26 MB）
///   engine\translation\vulkan\llama-server.exe   Vulkan GPU 包（约 30 MB）
///   engine\translation\cuda\llama-server.exe     CUDA GPU 包（约 220~370 MB）
///
/// Android 的 `llama-server` 在 jniLibs 里必须命名为 `libllama_server.so`，
/// 依赖库（libllama.so / libggml.so / libggml-cpu-android_*.so 等）同目录分发。
///
/// 开发期可用环境变量 `POLYFLIX_LLAMA_ENGINE_DIR` 覆盖用户导入目录。
library;

import 'dart:async';
import 'dart:io';

import '../../utils/native_file_helper.dart';
import '../engine_pack.dart';

/// 内置翻译引擎对应的 llama.cpp 官方版本（tag `b13710`）。
///
/// 同时对应 `android/app/src/main/jniLibs/arm64-v8a/` 下的二进制与
/// `third_party/llama_cpp/windows_cpu/` 下的 Windows CPU 引擎；升级内置引擎时同步修改。
const String kBundledLlamaEngineVersion = 'llama-b13710';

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
    this.version,
  });

  final String exePath;
  final String dirPath;
  final LlamaEngineKind kind;

  /// 是否为随应用内置的引擎（Android 位于 APK 的 nativeLibraryDir；
  /// Windows 位于安装目录的 `data/engine/translation/cpu`）。
  final bool bundled;

  /// llama.cpp 构建版本（如 `llama-b13683`）；读不到时为 null。
  final String? version;

  String get displayName {
    if (bundled) {
      return '${Platform.isAndroid ? '内置 ARM64 翻译引擎' : '内置 CPU 翻译引擎'}'
          '（$kBundledLlamaEngineVersion）';
    }
    final ver = version;
    return '${kind.label} 翻译引擎包${ver == null ? '' : '（$ver）'}';
  }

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
  /// Windows：扫描用户导入的官方预编译引擎包，并追加安装目录自带的内置 CPU 引擎。
  Future<List<LlamaEnginePack>> resolveAll() async {
    if (Platform.isAndroid) {
      final bundled = await _resolveBundledAndroidPack();
      return bundled == null ? const [] : [bundled];
    }

    final packs = <LlamaEnginePack>[];
    final seen = <String>{};
    final root = engineRootDir();
    if (root.existsSync()) {
      for (final exe in _findExecutables(root, 'llama-server.exe')) {
        final dir = File(exe).parent;
        final key = dir.path.toLowerCase();
        if (!seen.add(key)) continue;
        packs.add(
          LlamaEnginePack(
            exePath: exe,
            dirPath: dir.path,
            kind: _detectKind(dir),
            version: await _detectVersion(exe),
          ),
        );
      }
    }
    // 内置引擎放最后：resolvePreferred 里 GPU 优先；CPU 则先挑用户导入的包。
    final bundled = await _resolveBundledWindowsPack();
    if (bundled != null && seen.add(bundled.dirPath.toLowerCase())) {
      packs.add(bundled);
    }
    return packs;
  }

  /// 定位 Windows 随安装包内置的 CPU 翻译引擎；不存在时返回 null。
  Future<LlamaEnginePack?> _resolveBundledWindowsPack() async {
    if (!Platform.isWindows) return null;
    final sep = Platform.pathSeparator;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final dirPath = '$exeDir${sep}data${sep}engine${sep}translation${sep}cpu';
    final exePath = '$dirPath${sep}llama-server.exe';
    if (!File(exePath).existsSync()) return null;
    return LlamaEnginePack(
      exePath: exePath,
      dirPath: dirPath,
      kind: LlamaEngineKind.cpu,
      bundled: true,
      version: kBundledLlamaEngineVersion,
    );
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
      version: kBundledLlamaEngineVersion,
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
        message:
            'Android 端已内置 ARM64 翻译引擎（$kBundledLlamaEngineVersion），无需导入引擎包；导入 GGUF 模型即可使用',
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

  /// 已读取过的版本号缓存：`exe 路径|修改时间|大小` → 版本。
  static final Map<String, String?> _versionCache = {};

  /// 通过 `llama-server.exe --version` 读取 llama.cpp 构建号。
  ///
  /// 输出形如 `version: 1.2.0-dev (build 13683, commit d5805a310)`，
  /// 取 build 号拼成 `llama-b13683`；读取失败返回 null。
  static Future<String?> _detectVersion(String exePath) async {
    try {
      final stat = File(exePath).statSync();
      final key =
          '$exePath|${stat.modified.millisecondsSinceEpoch}|${stat.size}';
      if (_versionCache.containsKey(key)) return _versionCache[key];
      final result = await Process.run(exePath, [
        '--version',
      ], runInShell: false).timeout(const Duration(seconds: 5));
      final out = '${result.stdout}${result.stderr}';
      final match = RegExp(r'build\s+(\d+)').firstMatch(out);
      final version = match == null ? null : 'llama-b${match.group(1)}';
      _versionCache[key] = version;
      return version;
    } catch (_) {
      // 超时 / 无法执行：不阻塞设置页，按未知版本处理
      return null;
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
