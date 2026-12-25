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

  /// 所在目录名：同类型多个包靠它区分（如 `cuda` / `cuda-2`）。
  String get dirName => dirPath
      .split(Platform.pathSeparator)
      .where((s) => s.isNotEmpty)
      .last;

  String get displayName {
    if (bundled) {
      return '${Platform.isAndroid ? '内置 ARM64 翻译引擎' : '内置 CPU 翻译引擎'}'
          '（$kBundledLlamaEngineVersion）';
    }
    final ver = version;
    return '${kind.label} 翻译引擎包（$dirName${ver == null ? '' : ' $ver'}）';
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

/// 同类型翻译引擎包已存在时的决策回调（与识别引擎包的
/// [EngineDuplicateAction] 共用同一套语义）。
typedef LlamaEngineDuplicateHandler = Future<EngineDuplicateAction> Function(
  LlamaEngineKind kind,
  LlamaEnginePack existing,
);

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
    // 同类型存在多个用户导入包时按目录修改时间倒序（最近导入的在前），
    // 配合调用方的 firstOrNull 让「刚导入的包立刻生效」；再追加内置引擎。
    packs.sort((a, b) {
      final cmp = _lastModified(b.dirPath).compareTo(_lastModified(a.dirPath));
      return cmp != 0 ? cmp : a.dirPath.compareTo(b.dirPath);
    });
    // 内置引擎放最后：resolvePreferred 里 GPU 优先；CPU 则先挑用户导入的包。
    final bundled = await _resolveBundledWindowsPack();
    if (bundled != null && seen.add(bundled.dirPath.toLowerCase())) {
      packs.add(bundled);
    }
    return packs;
  }

  /// 同类型存在多个引擎包时取最近导入的（目录修改时间最新）。
  LlamaEnginePack _newest(List<LlamaEnginePack> packs) {
    final sorted = [...packs];
    sorted.sort((a, b) {
      final cmp = _lastModified(b.dirPath).compareTo(_lastModified(a.dirPath));
      return cmp != 0 ? cmp : a.dirPath.compareTo(b.dirPath);
    });
    return sorted.first;
  }

  DateTime _lastModified(String dirPath) {
    try {
      return Directory(dirPath).statSync().modified;
    } catch (_) {
      return DateTime.fromMillisecondsSinceEpoch(0);
    }
  }

  /// 规划落地目录：同类型已存在时追加序号（如 `cuda-2`），避免覆盖已有引擎包。
  Directory _allocateTargetDir(Directory root, LlamaEngineKind kind) {
    final sep = Platform.pathSeparator;
    var candidate = Directory('${root.path}$sep${kind.dirName}');
    var index = 2;
    while (candidate.existsSync()) {
      candidate = Directory('${root.path}$sep${kind.dirName}-$index');
      index++;
    }
    return candidate;
  }

  /// 按 zip 条目名判断引擎类型（用于解压前预检）。
  LlamaEngineKind _detectKindFromEntries(List<String> entries) {
    var hasVulkan = false;
    for (final entry in entries) {
      final name = entry.toLowerCase();
      if (!name.contains('ggml-')) continue;
      if (name.contains('cuda')) return LlamaEngineKind.cuda;
      if (name.contains('vulkan')) hasVulkan = true;
    }
    return hasVulkan ? LlamaEngineKind.vulkan : LlamaEngineKind.cpu;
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
  /// 与识别引擎包一致：发现已有同类型用户导入包时先调 [onDuplicateKind] 询问
  /// 替换 / 保留两个 / 取消（未提供回调时默认保留两个，不静默覆盖）。
  /// 导入前调用方应先停掉正在运行的翻译服务。
  Future<LlamaEngineImportResult> importFromZip(
    String zipPath, {
    void Function(int writtenBytes)? onProgress,
    LlamaEngineDuplicateHandler? onDuplicateKind,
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

      // 预检：先只读压缩包索引，同类型冲突在解压前就问清楚（大包解压很慢）。
      final entries = await EnginePackManager.listZipEntries(zipPath);
      EngineDuplicateAction? duplicateAction;
      LlamaEnginePack? existingSameKind;
      if (entries != null) {
        if (!entries.any(
          (e) => e.toLowerCase().endsWith('llama-server.exe'),
        )) {
          return const LlamaEngineImportResult(
            success: false,
            message: '压缩包内没有 llama-server.exe，不像是 llama.cpp 的引擎包',
          );
        }
        final probedKind = _detectKindFromEntries(entries);
        final sameKind = (await resolveAll())
            .where((p) => !p.bundled && p.kind == probedKind)
            .toList();
        if (sameKind.isNotEmpty) {
          existingSameKind = _newest(sameKind);
          duplicateAction = onDuplicateKind != null
              ? await onDuplicateKind(probedKind, existingSameKind)
              : EngineDuplicateAction.keepBoth;
          if (duplicateAction == EngineDuplicateAction.cancel) {
            return const LlamaEngineImportResult(
              success: false,
              message: '已取消导入：引擎目录中已有同类型的引擎包',
            );
          }
        }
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
      // 决定落地目录：替换则复用旧包目录（先整体删掉旧包），否则按类型分配
      // 新目录（如 cuda / cuda-2），不覆盖已有引擎包。
      final Directory target;
      if (duplicateAction == EngineDuplicateAction.replace &&
          existingSameKind != null) {
        target = Directory(existingSameKind.dirPath);
        try {
          if (target.existsSync()) target.deleteSync(recursive: true);
        } catch (e) {
          cleanup();
          return LlamaEngineImportResult(
            success: false,
            message: '替换旧引擎包失败（可能正在运行，请先停止翻译）：$e',
          );
        }
      } else {
        target = _allocateTargetDir(root, kind);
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
