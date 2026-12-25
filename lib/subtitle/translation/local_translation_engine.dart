/// 本地离线翻译引擎：通过 llama.cpp `llama-server` 的 OpenAI 兼容接口调用
/// Hy-MT3-1.8B-GGUF 等 GGUF 翻译模型。
///
/// 两种运行方式：
///  1. 自动拉起（默认）：导入 GGUF 模型后按需启动 `llama-server`，闲置 3 分钟自动关闭。
///     Windows 与 Android（64 位 ARM、Android 9+）均内置 CPU 引擎，只需导入模型；
///     Windows 还可另导入 CUDA / Vulkan 引擎包获得 GPU 加速；
///  2. 自定义端点：填写已启动的兼容服务地址（如 `http://127.0.0.1:8080/v1`），
///     既可用桌面端自启的 llama-server，也可让手机连接电脑上跑的翻译服务。
///
/// 提示词遵循 Hy-MT3 官方规范：无 system prompt、目标语言用中文全称、
/// 与 `tokenizer.chat_template` 配合（服务端需 `--jinja`）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'baidu_translation_engine.dart';
import 'llama_engine_pack.dart';
import 'llama_server_session.dart';
import 'translation_engine.dart';
import 'translation_model_manager.dart';

class LocalTranslationEngine implements TranslationEngine {
  LocalTranslationEngine({
    this.endpoint = '',
    this.modelFile = '',
    this.forceCpu = false,
    http.Client? httpClient,
  }) : _client = httpClient ?? http.Client();

  /// 自定义本地兼容服务地址；留空则自动拉起引擎包。
  final String endpoint;

  /// 已导入的 GGUF 模型文件名（自动拉起模式使用）。
  final String modelFile;

  /// 强制 CPU 推理（自动拉起模式使用）。
  final bool forceCpu;

  final http.Client _client;

  /// 单次请求最长等待时间（本地 1.8B 模型 CPU 推理一 batch 约需数秒到数十秒）。
  static const Duration requestTimeout = Duration(seconds: 180);

  @override
  String get id => 'local';

  @override
  String get displayName => normalizeEndpoint(endpoint).isEmpty
      ? '本地模型 · Hy-MT3 (离线)'
      : '本地兼容服务 (离线)';

  @override
  bool get isConfigured =>
      normalizeEndpoint(endpoint).isNotEmpty || modelFile.trim().isNotEmpty;

  @override
  String? get configurationError {
    if (isConfigured) return null;
    return '请先导入 Hy-MT3 GGUF 模型，或填写本地兼容服务地址';
  }

  @override
  Future<String> testConnection({String testText = 'Hello'}) async {
    final result = await translateBatch(
      texts: [testText],
      targetLanguage: 'zh-Hans',
    );
    final text = result.isNotEmpty ? result.first : '';
    if (text.trim().isEmpty) {
      throw const TranslationException('本地模型未返回翻译结果，请检查模型与引擎包是否匹配');
    }
    return text;
  }

  @override
  Future<List<String>> translateBatch({
    required List<String> texts,
    required String targetLanguage,
    String sourceLanguage = 'auto',
    String? contextTitle,
  }) async {
    if (texts.isEmpty) return const [];

    final apiEndpoint = await _resolveEndpoint();
    final cleanInputs = texts
        .map((t) => t.replaceAll('\r', ' ').replaceAll('\n', ' ').trim())
        .toList();

    final prompt = buildPrompt(
      lines: cleanInputs,
      targetLanguage: targetLanguage,
      contextTitle: contextTitle,
    );

    final raw = await _chat(
      apiEndpoint,
      prompt,
      maxTokens: _maxTokensFor(cleanInputs.length),
    );
    final lines = _splitOutputLines(raw);

    if (lines.length == cleanInputs.length) {
      return lines;
    }

    // 批量输出行数对不上时，逐条重试保证字幕与时间轴 1:1 对齐。
    // 空文本直接返回空串，避免无谓推理。
    final resolved = <String>[];
    for (final input in cleanInputs) {
      if (input.isEmpty) {
        resolved.add('');
        continue;
      }
      final singlePrompt = buildPrompt(
        lines: [input],
        targetLanguage: targetLanguage,
        contextTitle: contextTitle,
      );
      final singleRaw = await _chat(apiEndpoint, singlePrompt, maxTokens: 512);
      final singleLines = _splitOutputLines(singleRaw);
      resolved.add(singleLines.isNotEmpty ? singleLines.first : input);
    }
    return resolved;
  }

  /// 构造 Hy-MT3 翻译提示词（公开便于单元测试）。
  ///
  /// - 目标语言必须写中文全称（如「简体中文」「日语」），不能写 `zh-Hans`；
  /// - 多行批量时要求逐行输出、不编号、不解释，并在行数不符时由调用方回退逐条；
  /// - [contextTitle] 经片名清洗门禁过滤，避免哈希串/录制前缀带偏模型。
  static String buildPrompt({
    required List<String> lines,
    required String targetLanguage,
    String? contextTitle,
  }) {
    final lang = TranslationLanguage.findByCode(targetLanguage).hyMtName;
    final cleanTitle = BaiduTranslationEngine.sanitizeVideoTitle(contextTitle);
    final contextBlock = (cleanTitle != null && cleanTitle.isNotEmpty)
        ? '*【背景信息】*\n$cleanTitle\n\n'
        : '';

    if (lines.length == 1) {
      final lead = contextBlock.isEmpty ? '将' : '请结合背景信息将';
      return '$contextBlock$lead以下文本翻译为 $lang，'
          '风格贴合影视字幕、口语自然，注意只需要输出翻译后的结果，不要额外解释：\n\n'
          '${lines.first}';
    }

    return '$contextBlock将下面每一行字幕分别翻译为 $lang，'
        '风格贴合影视字幕、口语自然。严格保持行数与顺序一致，'
        '只逐行输出译文，不要编号、不要解释、不要合并或增删行：\n\n'
        '${lines.join('\n')}';
  }

  /// 规范自定义端点：去掉末尾斜杠与 `/chat/completions`，确保以 `/v1` 结尾。
  static String normalizeEndpoint(String raw) {
    var e = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (e.isEmpty) return '';
    if (e.endsWith('/chat/completions')) {
      e = e.substring(0, e.length - '/chat/completions'.length);
    }
    if (!e.endsWith('/v1')) e = '$e/v1';
    return e;
  }

  Future<String> _resolveEndpoint() async {
    final external = normalizeEndpoint(endpoint);
    if (external.isNotEmpty) return external;

    final modelPath = await TranslationModelManager.instance.resolveModelPath(
      modelFile,
    );
    if (modelPath == null) {
      throw TranslationException(
        '未找到已导入的本地翻译模型（$modelFile）。请在设置中导入 Hy-MT3 GGUF 模型，'
        '或填写自定义本地服务地址。',
      );
    }

    final pack = await LlamaEnginePackManager.instance.resolvePreferred(
      allowGpu: !forceCpu,
    );
    if (pack == null) {
      throw TranslationException(
        Platform.isAndroid
            ? '未找到内置翻译引擎（$kBundledLlamaEngineVersion，仅 64 位 ARM 且 Android 9 及以上设备支持）。'
                  '请切换为「连接已有服务」，或更换支持的设备。'
            : '未找到本地翻译引擎（$kBundledLlamaEngineVersion 内置引擎缺失，应用安装可能不完整）。'
                  '请重新安装应用，或在设置中导入 llama.cpp 官方 Windows 引擎包，'
                  '或填写已启动的本地服务地址。',
      );
    }

    try {
      final session = await LlamaServerSession.acquire(
        pack: pack,
        modelPath: modelPath,
        forceCpu: forceCpu,
      );
      return session.endpoint;
    } on LlamaServerException catch (e) {
      throw TranslationException(e.message);
    }
  }

  Future<String> _chat(
    String apiEndpoint,
    String prompt, {
    required int maxTokens,
  }) async {
    final uri = Uri.parse('$apiEndpoint/chat/completions');
    final body = jsonEncode({
      'messages': [
        {'role': 'user', 'content': prompt},
      ],
      // Hy-MT3-1.8B 官方推荐采样参数
      'temperature': 0.7,
      'top_p': 0.6,
      'top_k': 20,
      'repeat_penalty': 1.05,
      'max_tokens': maxTokens,
      'stream': false,
    });

    http.Response response;
    try {
      response = await _client
          .post(uri, headers: {'Content-Type': 'application/json'}, body: body)
          .timeout(requestTimeout);
    } on TimeoutException {
      throw TranslationException(
        '本地翻译服务响应超时（$apiEndpoint）。若使用 CPU 推理，可尝试换用 Q4_K_M 模型或 GPU 引擎包。',
      );
    } on SocketException catch (e) {
      throw TranslationException(
        '无法连接本地翻译服务（$apiEndpoint）：$e。请确认应用安装完整或引擎包已导入、服务已启动。',
      );
    } catch (e) {
      throw TranslationException('请求本地翻译服务失败：$e');
    }

    if (response.statusCode != 200) {
      String detail = response.body;
      try {
        final map = jsonDecode(response.body) as Map<String, dynamic>;
        final err = map['error'];
        if (err is Map && err['message'] is String) {
          detail = err['message'] as String;
        } else if (err is String) {
          detail = err;
        }
      } catch (_) {}
      if (detail.length > 400) detail = detail.substring(0, 400);
      throw TranslationException('本地翻译服务返回 ${response.statusCode}：$detail');
    }

    try {
      final map =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final choices = map['choices'] as List<dynamic>?;
      if (choices == null || choices.isEmpty) {
        throw const TranslationException('本地翻译服务未返回 choices');
      }
      final message = (choices.first as Map<String, dynamic>)['message'];
      final content = (message as Map<String, dynamic>?)?['content'];
      if (content is! String) {
        throw const TranslationException('本地翻译服务返回的内容格式异常');
      }
      return content;
    } on TranslationException {
      rethrow;
    } catch (e) {
      throw TranslationException('解析本地翻译结果失败：$e');
    }
  }

  int _maxTokensFor(int lineCount) {
    // 目标语言通常比原文短或相当；给每行留足 128 token 的余量。
    return (128 * lineCount).clamp(256, 4096);
  }

  /// 清洗模型输出并按行拆分，去掉模型偶尔带出的反引号/代码块/序号。
  static List<String> _splitOutputLines(String raw) {
    var text = raw.replaceAll('\r\n', '\n').trim();
    if (text.startsWith('```')) {
      final firstBreak = text.indexOf('\n');
      if (firstBreak > 0) text = text.substring(firstBreak + 1).trim();
      if (text.endsWith('```')) {
        text = text.substring(0, text.length - 3).trim();
      }
    }
    return text
        .split('\n')
        .map((line) => _cleanLine(line))
        .where((line) => line.isNotEmpty)
        .toList();
  }

  static String _cleanLine(String line) {
    var s = line.trim();
    // 去掉批量输出时模型偶尔自行添加的行首序号，如 "1. " / "1) "
    s = s.replaceFirst(RegExp(r'^\d{1,3}[.)、]\s+'), '').trim();
    // 去掉整行被反引号包住的情况（少数 prompt 模板会把原文用 ` 包起来）
    if (s.startsWith('`') && s.endsWith('`') && s.length >= 2) {
      s = s.substring(1, s.length - 1).trim();
    }
    return s;
  }

  void close() => _client.close();
}
