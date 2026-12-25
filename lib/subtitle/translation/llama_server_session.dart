/// 通过引擎包里的 `llama-server`（Windows 为 `llama-server.exe`，Android 为
/// 随 APK 内置的 `libllama_server.so`）提供本地翻译能力（OpenAI 兼容接口）。
///
/// 生命周期与 [WhisperServerSession] 一致：按「引擎包 + 模型 + 是否强制 CPU」复用，
/// 闲置 3 分钟后自动关闭，避免长期占用内存/显存。
///
/// 关键启动参数：
///  - `--jinja`：加载 GGUF 内置的 chat template（Hy-MT3 必须，否则模板不生效）；
///  - `-c 8192 -np 1`：官方推荐上下文，单并发槽位避免多份 KV 缓存占内存；
///    手机端内存更紧张，降到 4096（字幕批量 prompt 远短于此）；
///  - `-ngl 99` / `-ngl 0`：GPU 引擎包卸载全部层，CPU 包或强制 CPU 时纯 CPU 推理；
///  - 采样参数按 Hy-MT3 官方推荐：temp 0.7 / top-p 0.6 / top-k 20 / repeat-penalty 1.05。
///
/// Android 特例：内置引擎各 `.so` 之间按 SONAME 互相依赖且没有 RUNPATH，必须把
/// nativeLibraryDir 放进 `LD_LIBRARY_PATH` 才能被动态链接器找到。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'llama_engine_pack.dart';

/// 一个常驻的 llama-server 会话。
class LlamaServerSession {
  LlamaServerSession._(
    this._process, {
    required this.pack,
    required this.modelPath,
    required this.forceCpu,
    required this.port,
  }) : _client = HttpClient()..connectionTimeout = const Duration(seconds: 5);

  static LlamaServerSession? _current;
  static Future<LlamaServerSession>? _starting;

  /// 闲置多久后自动关闭服务进程。
  static const Duration idleTimeout = Duration(minutes: 3);

  /// 模型加载就绪的最长等待时间（首次从磁盘加载 1.9GB 模型需要一些时间）。
  static const Duration startupTimeout = Duration(seconds: 120);

  final LlamaEnginePack pack;
  final String modelPath;
  final bool forceCpu;
  final int port;
  final Process _process;
  final HttpClient _client;

  Timer? _idleTimer;
  bool _exited = false;
  final List<String> _logTail = [];

  bool get isAlive => !_exited;

  /// OpenAI 兼容 API 基址（不含 `/chat/completions`）。
  String get endpoint => 'http://127.0.0.1:$port/v1';

  /// 启动（或复用）一个服务会话；失败时抛出 [LlamaServerException]。
  static Future<LlamaServerSession> acquire({
    required LlamaEnginePack pack,
    required String modelPath,
    bool forceCpu = false,
  }) {
    final current = _current;
    if (current != null &&
        current.isAlive &&
        current.modelPath == modelPath &&
        current.forceCpu == forceCpu &&
        current.pack.exePath == pack.exePath) {
      current.keepAlive();
      return Future.value(current);
    }

    final starting = _starting;
    if (starting != null) return starting;

    final future = _start(pack, modelPath, forceCpu);
    _starting = future;
    return future.whenComplete(() => _starting = null);
  }

  static Future<LlamaServerSession> _start(
    LlamaEnginePack pack,
    String modelPath,
    bool forceCpu,
  ) async {
    await shutdownAny();

    Process? process;
    try {
      final port = await _pickFreePort();
      final useGpu = pack.supportsGpu && !forceCpu;
      final args = <String>[
        '-m',
        modelPath,
        '--jinja',
        '--host',
        '127.0.0.1',
        '--port',
        '$port',
        '-c',
        Platform.isAndroid ? '4096' : '8192',
        '-np',
        '1',
        '-ngl',
        useGpu ? '99' : '0',
        '--temp',
        '0.7',
        '--top-p',
        '0.6',
        '--top-k',
        '20',
        '--repeat-penalty',
        '1.05',
      ];
      final env = <String, String>{};
      if (Platform.isAndroid) {
        final prev = Platform.environment['LD_LIBRARY_PATH'];
        env['LD_LIBRARY_PATH'] = (prev == null || prev.isEmpty)
            ? pack.dirPath
            : '${pack.dirPath}:$prev';
      }
      process = await Process.start(
        pack.exePath,
        args,
        workingDirectory: pack.dirPath,
        environment: env.isEmpty ? null : env,
        includeParentEnvironment: true,
        runInShell: false,
      );

      final session = LlamaServerSession._(
        process,
        pack: pack,
        modelPath: modelPath,
        forceCpu: forceCpu,
        port: port,
      );
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(session._onLogLine);
      process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(session._onLogLine);
      process.exitCode.then((_) => session._exited = true);

      final ready = await session._waitReady(startupTimeout);
      if (!ready) {
        final tailLines = session._logTail.length > 6
            ? session._logTail.sublist(session._logTail.length - 6)
            : session._logTail;
        final tail = tailLines.join(' | ');
        await session.shutdown();
        throw LlamaServerException('本地翻译引擎启动失败或超时。$tail');
      }
      session.keepAlive();
      _current = session;
      return session;
    } on LlamaServerException {
      rethrow;
    } catch (e) {
      try {
        process?.kill();
      } catch (_) {}
      throw LlamaServerException('无法启动本地翻译引擎：$e');
    }
  }

  /// 关闭当前会话（模型切换、导入新引擎包、退出时调用）。
  static Future<void> shutdownAny() async {
    final current = _current;
    _current = null;
    if (current != null) {
      await current.shutdown();
    }
  }

  static Future<int> _pickFreePort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  void _onLogLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    _logTail.add(trimmed);
    if (_logTail.length > 200) _logTail.removeAt(0);
  }

  /// 轮询 `/health` 直到服务就绪或进程退出。
  Future<bool> _waitReady(Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    final uri = Uri.parse('http://127.0.0.1:$port/health');
    while (DateTime.now().isBefore(deadline)) {
      if (_exited) return false;
      try {
        final req = await _client.getUrl(uri);
        final resp = await req.close().timeout(const Duration(seconds: 2));
        final body = await resp.transform(utf8.decoder).join();
        if (resp.statusCode == 200 && body.contains('"ok"')) return true;
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 250));
    }
    return false;
  }

  void keepAlive() {
    _idleTimer?.cancel();
    _idleTimer = Timer(idleTimeout, () {
      if (identical(_current, this)) {
        _current = null;
      }
      shutdown();
    });
  }

  Future<void> shutdown() async {
    _idleTimer?.cancel();
    _idleTimer = null;
    _client.close(force: true);
    if (_exited) return;
    _exited = true;
    try {
      _process.kill();
      await _process.exitCode.timeout(
        const Duration(seconds: 3),
        onTimeout: () {
          try {
            _process.kill(ProcessSignal.sigkill);
          } catch (_) {}
          return -1;
        },
      );
    } catch (_) {}
  }
}

/// 本地翻译引擎启动异常。
class LlamaServerException implements Exception {
  const LlamaServerException(this.message);

  final String message;

  @override
  String toString() => message;
}
