/// 翻译调度服务：协调翻译引擎分包、速率节流、进度通知与结果持久化缓存。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../settings/app_settings.dart';
import '../../utils/native_file_helper.dart';
import '../subtitle_generator.dart';
import 'azure_translation_engine.dart';
import 'baidu_translation_engine.dart';
import 'local_translation_engine.dart';
import 'translation_engine.dart';

/// 一份已落盘的翻译缓存元信息（供多版本字幕目录列出可选译文）。
class TranslationCacheInfo {
  const TranslationCacheInfo({
    required this.filePath,
    required this.sourceKey,
    required this.sourceType,
    required this.targetLang,
    required this.variantKey,
    required this.variantLabel,
    required this.entries,
    this.createdAt,
  });

  final String filePath;
  final String sourceKey;

  /// 字幕来源：`asr_<modelId>` 或 `builtin_<trackIndex>`。
  final String sourceType;
  final String targetLang;

  /// 细粒度翻译版本键（区分本地具体 GGUF / 本地服务地址 / 百度 llm 与 nmt）。
  final String variantKey;

  /// 面向用户的翻译方式短名（如「本地 Hy-MT3-1.8B-Q8_0」「百度大模型」）。
  final String variantLabel;
  final List<SubtitleEntry> entries;
  final String? createdAt;

  /// 同一原文 + 目标语言 + 翻译方式的版本稳定标识。
  String get versionId => '$sourceType|$targetLang|$variantKey';
}

class TranslationService {
  TranslationService._();
  static final TranslationService instance = TranslationService._();

  /// 由当前配置生成细粒度翻译版本键，保证不同本地模型 / 不同服务地址 /
  /// 百度大模型与通用模式各自拥有独立缓存，不再互相覆盖。
  ///
  /// 纯函数，不依赖全局状态，便于单测覆盖。
  static String buildVariantKey({
    required String mode,
    required String provider,
    required String baiduModelType,
    required String localEndpoint,
    required String localModelFile,
  }) {
    if (mode == 'local') {
      final endpoint = LocalTranslationEngine.normalizeEndpoint(localEndpoint);
      if (endpoint.isNotEmpty) {
        final digest = md5.convert(utf8.encode(endpoint)).toString().substring(0, 8);
        return 'local:endpoint:$digest';
      }
      final model = localModelFile.trim().split(Platform.pathSeparator).last;
      if (model.isNotEmpty) {
        return 'local:gguf:$model';
      }
      return 'local:default';
    }
    if (provider == 'azure') return 'azure';
    return baiduModelType == 'nmt' ? 'baidu:nmt' : 'baidu:llm';
  }

  /// 当前设置对应的翻译版本键。
  String get currentVariantKey => buildVariantKey(
        mode: aiTranslationMode.value,
        provider: aiTranslationProvider.value,
        baiduModelType: aiBaiduModelType.value,
        localEndpoint: aiLocalEndpoint.value,
        localModelFile: aiLocalModelFile.value,
      );

  /// 由版本键推导面向用户的短名（用于字幕后缀）。
  static String variantDisplayName(String variantKey) {
    if (variantKey.startsWith('local:gguf:')) {
      final file = variantKey.substring('local:gguf:'.length);
      final stem = file.toLowerCase().endsWith('.gguf')
          ? file.substring(0, file.length - 5)
          : file;
      return '本地 $stem';
    }
    if (variantKey.startsWith('local:endpoint:')) return '本地兼容服务';
    if (variantKey == 'local:default' || variantKey == 'local') return '本地模型';
    if (variantKey == 'baidu:llm') return '百度大模型';
    if (variantKey == 'baidu:nmt') return '百度通用';
    if (variantKey == 'baidu') return '百度翻译';
    if (variantKey == 'azure') return '微软 Azure';
    return variantKey;
  }

  /// 把版本键转成安全的文件名片段（冒号、斜杠等一律替换，长度封顶）。
  static String variantFileToken(String variantKey) {
    final token = variantKey
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    return token.length > 48 ? token.substring(0, 48) : token;
  }

  /// 当前配置对应的翻译方式短名（含具体本地模型名）。
  String get currentVariantLabel {
    final key = currentVariantKey;
    if (key.startsWith('local:gguf:')) return variantDisplayName(key);
    if (key.startsWith('local:endpoint:')) {
      final ep = LocalTranslationEngine.normalizeEndpoint(aiLocalEndpoint.value);
      final host = ep.replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'/v1$'), '');
      return '本地服务 $host';
    }
    return variantDisplayName(key);
  }

  /// 根据全局配置动态构建当前选中的翻译引擎。
  TranslationEngine getActiveEngine() {
    if (aiTranslationMode.value == 'local') {
      final useEndpoint = aiLocalSubMode.value == 'endpoint';
      return LocalTranslationEngine(
        endpoint: useEndpoint ? aiLocalEndpoint.value : '',
        modelFile: useEndpoint ? '' : aiLocalModelFile.value,
        forceCpu: aiLocalForceCpu.value,
      );
    }

    final provider = aiTranslationProvider.value;
    switch (provider) {
      case 'azure':
        return AzureTranslationEngine(
          key: aiAzureKey.value,
          region: aiAzureRegion.value,
          endpoint: aiAzureEndpoint.value,
        );
      case 'baidu':
      default:
        return BaiduTranslationEngine(
          appId: aiBaiduAppId.value,
          secretKey: aiBaiduSecretKey.value,
          modelType: aiBaiduModelType.value,
        );
    }
  }

  /// 检查当前配置的翻译引擎是否就绪（凭据是否填写）。
  ({bool isConfigured, String? errorMessage}) checkConfiguration() {
    final engine = getActiveEngine();
    if (!engine.isConfigured) {
      return (isConfigured: false, errorMessage: engine.configurationError);
    }
    return (isConfigured: true, errorMessage: null);
  }

  /// 测试当前配置的引擎可用性。
  Future<String> testCurrentEngine({String testText = 'Hello'}) async {
    final engine = getActiveEngine();
    return await engine.testConnection(testText: testText);
  }

  /// 将一组字幕条目分批翻译为目标语言。
  ///
  /// [entries]: 待翻译字幕列表。
  /// [targetLanguage]: 目标语言（如 zh-Hans）。
  /// [contextTitle]: 可选的视频标题/文件名（用于大模型提取语境背景）。
  /// [onProgress]: 进度回调 (已翻译条数, 总条数)。
  /// [isCancelled]: 取消检查函数。
  ///
  /// 返回翻译完成（带有 `translatedText`）的新字幕列表。
  Future<List<SubtitleEntry>> translateEntries({
    required List<SubtitleEntry> entries,
    required String targetLanguage,
    String sourceLanguage = 'auto',
    String? contextTitle,
    void Function(int translated, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (entries.isEmpty) return const [];

    final engine = getActiveEngine();
    if (!engine.isConfigured) {
      throw TranslationException(engine.configurationError ?? '未配置翻译服务凭据');
    }
    final batchSize = _resolveBatchSize(engine.id);
    final delayBetweenBatches = _resolveDelay(engine.id);

    final total = entries.length;
    final results = <SubtitleEntry>[];

    onProgress?.call(0, total);

    for (int i = 0; i < total; i += batchSize) {
      if (isCancelled?.call() == true) {
        throw const TranslationException('翻译任务已取消');
      }

      final end = (i + batchSize < total) ? (i + batchSize) : total;
      final currentChunk = entries.sublist(i, end);
      final rawTexts = currentChunk.map((e) => e.text).toList();

      List<String> translatedTexts = const [];
      int retryCount = 0;
      while (true) {
        try {
          translatedTexts = await engine.translateBatch(
            texts: rawTexts,
            targetLanguage: targetLanguage,
            sourceLanguage: sourceLanguage,
            contextTitle: contextTitle,
          );
          break;
        } catch (e) {
          retryCount++;
          if (retryCount >= 2 || isCancelled?.call() == true) {
            rethrow;
          }
          // 遇到频控或瞬时抖动，短暂停顿后重试
          await Future.delayed(const Duration(milliseconds: 1500));
        }
      }

      for (int k = 0; k < currentChunk.length; k++) {
        final original = currentChunk[k];
        final trans = (k < translatedTexts.length) ? translatedTexts[k] : '';
        results.add(SubtitleEntry(
          start: original.start,
          end: original.end,
          text: original.text,
          translatedText: trans.isNotEmpty ? trans : original.translatedText,
        ));
      }

      onProgress?.call(results.length, total);

      if (end < total && delayBetweenBatches > 0) {
        await Future.delayed(Duration(milliseconds: delayBetweenBatches));
      }
    }

    return results;
  }

  int _resolveBatchSize(String engineId) {
    switch (engineId) {
      case 'azure':
        return 40; // Azure 原生支持最多 100 组，40 组兼顾稳定与并发
      case 'local':
        return 8; // 本地小模型一次 8 行兼顾推理速度与逐行对齐可靠性
      case 'baidu':
      default:
        return 25; // 百度建议单次 <6000 字节
    }
  }

  int _resolveDelay(String engineId) {
    switch (engineId) {
      case 'baidu':
        // 百度个人免费版 QPS=1，设 1000ms 间隔保障不被 54003 拦截
        return 1000;
      case 'local':
        return 0; // 本地推理无需节流
      case 'azure':
      default:
        return 150;
    }
  }

  // ------------------------------------------------------------------ 缓存管理

  /// 新版翻译缓存文件名：版本键参与命名与哈希，不同本地模型 / 服务地址互不覆盖。
  String _generateCacheFileName({
    required String sourceKey,
    required String sourceType,
    required String targetLang,
    required String variantKey,
  }) {
    final cleanName = _extractCleanBaseName(sourceKey);
    final hash = md5
        .convert(utf8.encode('$sourceKey#$sourceType#$variantKey'))
        .toString()
        .substring(0, 8);
    return 'trans_${cleanName}_${sourceType}_${targetLang}_'
        '${variantFileToken(variantKey)}_$hash.json';
  }

  /// 旧版文件名（只有粗粒度 engineId，用于兼容历史缓存与旧数据读取）。
  String _legacyCacheFileName({
    required String sourceKey,
    required String sourceType,
    required String targetLang,
    required String engineId,
  }) {
    final cleanName = _extractCleanBaseName(sourceKey);
    final hash = md5
        .convert(utf8.encode('$sourceKey#$sourceType'))
        .toString()
        .substring(0, 8);
    return 'trans_${cleanName}_${sourceType}_${targetLang}_${engineId}_$hash.json';
  }

  String _extractCleanBaseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final seg = normalized.split('/').lastWhere((s) => s.isNotEmpty, orElse: () => 'video');
    final dot = seg.lastIndexOf('.');
    return (dot > 0 ? seg.substring(0, dot) : seg).replaceAll(RegExp(r'[\\/:*?"<>| ]'), '_');
  }

  /// 保存翻译结果到磁盘缓存。
  ///
  /// 新版调用方应传入 [variantKey]（来自 [currentVariantKey]）与 [variantLabel]，
  /// 这样同一视频同一原文不同翻译方式可以并存；省略时按 [engineId] 兼容旧行为。
  Future<void> saveTranslationCache({
    required String sourceKey,
    required String sourceType,
    required String targetLang,
    required String engineId,
    required List<SubtitleEntry> entries,
    String? variantKey,
    String? variantLabel,
  }) async {
    try {
      final dir = NativeFileHelper.desktopSubtitleCacheDir();
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }

      final effectiveKey = variantKey ?? engineId;
      final fileName = _generateCacheFileName(
        sourceKey: sourceKey,
        sourceType: sourceType,
        targetLang: targetLang,
        variantKey: effectiveKey,
      );
      final file = File('${dir.path}${Platform.pathSeparator}$fileName');

      final data = {
        'version': 2,
        'sourceKey': sourceKey,
        'sourceType': sourceType,
        'targetLang': targetLang,
        'engineId': engineId,
        'variantKey': effectiveKey,
        'variantLabel': variantLabel ?? variantDisplayName(effectiveKey),
        'createdAt': DateTime.now().toIso8601String(),
        'entries': entries.map((e) => e.toJson()).toList(growable: false),
      };

      await file.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {}
  }

  /// 加载磁盘中的翻译缓存。
  ///
  /// 优先精确命中 [variantKey]；找不到时回退到 [engineId] 对应的旧版缓存，
  /// 保证老用户升级后仍能直接读到之前的译文。
  Future<List<SubtitleEntry>?> loadTranslationCache({
    required String sourceKey,
    required String sourceType,
    required String targetLang,
    required String engineId,
    String? variantKey,
  }) async {
    try {
      final dir = NativeFileHelper.desktopSubtitleCacheDir();
      if (!dir.existsSync()) return null;

      final effectiveKey = variantKey ?? engineId;
      final candidates = <String>[
        _generateCacheFileName(
          sourceKey: sourceKey,
          sourceType: sourceType,
          targetLang: targetLang,
          variantKey: effectiveKey,
        ),
        if (variantKey != null)
          _legacyCacheFileName(
            sourceKey: sourceKey,
            sourceType: sourceType,
            targetLang: targetLang,
            engineId: engineId,
          ),
      ];

      for (final name in candidates) {
        final file = File('${dir.path}${Platform.pathSeparator}$name');
        if (!await file.exists()) continue;
        final entries = _parseCacheEntries(file);
        if (entries != null && entries.isNotEmpty) return entries;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 扫描这个视频在磁盘上的全部翻译缓存（含不同模型 / 服务商的历史版本）。
  Future<List<TranslationCacheInfo>> listTranslationCaches(String sourceKey) async {
    final result = <TranslationCacheInfo>[];
    try {
      final dir = NativeFileHelper.desktopSubtitleCacheDir();
      if (!dir.existsSync()) return result;
      final cleanName = _extractCleanBaseName(sourceKey);
      final prefix = 'trans_${cleanName}_';
      final seen = <String>{};

      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.startsWith(prefix)) continue;

        try {
          final decoded = jsonDecode(await entity.readAsString());
          if (decoded is! Map<String, dynamic>) continue;
          final storedKey = decoded['sourceKey'] as String?;
          if (storedKey == null || !SubtitleGenerator.isSameVideoPath(storedKey, sourceKey)) {
            continue;
          }
          final srcType = decoded['sourceType'] as String?;
          final lang = decoded['targetLang'] as String?;
          final rawList = decoded['entries'] as List<dynamic>?;
          if (srcType == null || lang == null || rawList == null || rawList.isEmpty) {
            continue;
          }
          final entries = rawList
              .map((j) => SubtitleEntry.fromJson(j as Map<String, dynamic>))
              .toList();
          final vKey = (decoded['variantKey'] as String?) ??
              (decoded['engineId'] as String?) ??
              'unknown';
          final label = (decoded['variantLabel'] as String?) ?? variantDisplayName(vKey);
          final info = TranslationCacheInfo(
            filePath: entity.path,
            sourceKey: storedKey,
            sourceType: srcType,
            targetLang: lang,
            variantKey: vKey,
            variantLabel: label,
            entries: entries,
            createdAt: decoded['createdAt'] as String?,
          );
          if (seen.add(info.versionId)) result.add(info);
        } catch (_) {
          continue;
        }
      }
    } catch (_) {}
    result.sort((a, b) => (b.createdAt ?? '').compareTo(a.createdAt ?? ''));
    return result;
  }

  /// 兼容读取新旧两种缓存 JSON 格式（旧版直接存 List，新版存 Map）。
  List<SubtitleEntry>? _parseCacheEntries(File file) {
    final decoded = jsonDecode(file.readAsStringSync());
    final rawList = decoded is List<dynamic>
        ? decoded
        : (decoded is Map<String, dynamic> ? decoded['entries'] as List<dynamic>? : null);
    if (rawList == null || rawList.isEmpty) return null;
    return rawList.map((j) => SubtitleEntry.fromJson(j as Map<String, dynamic>)).toList();
  }

  /// 删除指定源与语言的翻译缓存。
  ///
  /// 传入 [variantKey] 时只删该翻译方式；不传时按 [engineId] 清理对应新旧缓存。
  Future<void> deleteTranslationCache({
    required String sourceKey,
    required String sourceType,
    String? targetLang,
    String? engineId,
    String? variantKey,
  }) async {
    try {
      final dir = NativeFileHelper.desktopSubtitleCacheDir();
      if (!dir.existsSync()) return;

      if (targetLang != null && engineId != null) {
        final names = <String>[
          _generateCacheFileName(
            sourceKey: sourceKey,
            sourceType: sourceType,
            targetLang: targetLang,
            variantKey: variantKey ?? engineId,
          ),
          _legacyCacheFileName(
            sourceKey: sourceKey,
            sourceType: sourceType,
            targetLang: targetLang,
            engineId: engineId,
          ),
        ];
        for (final name in names) {
          final file = File('${dir.path}${Platform.pathSeparator}$name');
          if (await file.exists()) await file.delete();
        }
      } else {
        final cleanName = _extractCleanBaseName(sourceKey);
        final prefix = 'trans_${cleanName}_${sourceType}_';
        for (final entity in dir.listSync()) {
          if (entity is File &&
              entity.path.split(Platform.pathSeparator).last.startsWith(prefix)) {
            try {
              entity.deleteSync();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }
}
