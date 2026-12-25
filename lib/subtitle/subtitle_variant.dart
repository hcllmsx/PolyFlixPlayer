/// 字幕版本目录：把同一视频的多个识别模型字幕与多种翻译版本统一建模，
/// 供播放页主/副字幕下拉直接列出、切换并展示来源后缀。
library;

import 'ai_task_manager.dart';
import 'model_manager.dart';
import 'subtitle_generator.dart';
import 'translation/translation_engine.dart';
import 'translation/translation_service.dart';

/// 字幕版本类别。
enum SubtitleVariantKind {
  /// 语音识别原文字幕（每个识别模型一份）。
  asrOriginal,

  /// 翻译字幕（来源可以是某个模型的识别字幕，也可以是视频内置字幕轨）。
  translated,
}

/// 一份可独立选择、可显示来源后缀的字幕版本。
class SubtitleVariant {
  const SubtitleVariant({
    required this.id,
    required this.kind,
    required this.sourceType,
    required this.label,
    required this.entries,
    this.asrModelId,
    this.builtinTrackIndex,
    this.translationVariantKey,
    this.translationLabel,
    this.targetLang,
    this.badge,
    this.createdAt,
  });

  /// 下拉与记忆用的稳定 id。
  final String id;
  final SubtitleVariantKind kind;

  /// 来源标识：`asr_<modelId>` 或 `builtin_<trackIndex>`。
  final String sourceType;

  /// 完整显示名（含识别模型 / 翻译方式 / 目标语言后缀）。
  final String label;

  /// 短徽标（标明由哪个识别模型或内置轨产出）。
  final String? badge;

  final List<SubtitleEntry> entries;
  final String? asrModelId;
  final int? builtinTrackIndex;
  final String? translationVariantKey;
  final String? translationLabel;
  final String? targetLang;
  final String? createdAt;

  bool get isTranslated => kind == SubtitleVariantKind.translated;

  /// 识别原文字幕的版本 id。
  static String asrId(String modelId) => 'ai_asr:$modelId';

  /// 翻译字幕的版本 id。
  static String translatedId({
    required String sourceType,
    required String variantKey,
    required String targetLang,
  }) =>
      'ai_trans:$sourceType|$variantKey|$targetLang';

  /// 识别模型的短显示名（如 `Whisper SMALL`）。
  static String asrModelLabel(String modelId) => modelId.trim().isEmpty
      ? '未知模型'
      : 'Whisper ${modelId.toUpperCase()}';

  /// 识别原文字幕的后缀显示名。
  static String asrLabel(String modelId) =>
      'AI 原字幕 · ${asrModelLabel(modelId)}';

  /// 翻译字幕的后缀显示名。
  static String translatedLabel({
    required String translationLabel,
    required String targetLang,
  }) {
    final lang = TranslationLanguage.findByCode(targetLang).name;
    return 'AI 翻译 · $translationLabel → $lang';
  }

  /// 来源徽标：让译文版本也能看出基于哪份原文。
  static String? sourceBadge(String sourceType) {
    if (sourceType.startsWith('asr_')) {
      return asrModelLabel(sourceType.substring('asr_'.length));
    }
    if (sourceType.startsWith('builtin_')) {
      final idx = sourceType.substring('builtin_'.length);
      return '内置轨 $idx';
    }
    return null;
  }

  /// 判断某个字幕 id 是否属于 AI 版本（主/副通道、音频舞台共用）。
  static bool isAiSubId(String id) =>
      id.startsWith('ai_asr:') || id.startsWith('ai_trans:');
}

/// 从磁盘缓存构建某个视频的全部可选字幕版本。
abstract final class SubtitleVariantCatalog {
  /// [cacheKey] 用于查找磁盘缓存（PFLX 下为稳定文件路径）。
  static Future<List<SubtitleVariant>> loadForVideo(String cacheKey) async {
    final variants = <SubtitleVariant>[];
    final seen = <String>{};

    // 1. 各识别模型产出的原文字幕
    final modelIds = await AiTaskManager.instance.getCachedModelIds(cacheKey);
    for (final modelId in modelIds) {
      final entries = await AiTaskManager.instance.loadCachedSubtitles(
        cacheKey,
        modelId: modelId,
      );
      if (entries == null || entries.isEmpty) continue;
      final id = SubtitleVariant.asrId(modelId);
      if (!seen.add(id)) continue;
      variants.add(SubtitleVariant(
        id: id,
        kind: SubtitleVariantKind.asrOriginal,
        sourceType: 'asr_$modelId',
        asrModelId: modelId,
        label: SubtitleVariant.asrLabel(modelId),
        badge: '已识别',
        entries: entries,
      ));
    }

    // 2. 各来源 × 各目标语言 × 各翻译方式的译文（不同本地模型 / 服务商并存）
    final translations = await TranslationService.instance.listTranslationCaches(cacheKey);
    for (final cache in translations) {
      final hasTranslation = cache.entries.any(
        (e) => e.translatedText != null && e.translatedText!.isNotEmpty,
      );
      if (!hasTranslation) continue;
      final id = SubtitleVariant.translatedId(
        sourceType: cache.sourceType,
        variantKey: cache.variantKey,
        targetLang: cache.targetLang,
      );
      if (!seen.add(id)) continue;
      final asrModelId = cache.sourceType.startsWith('asr_')
          ? cache.sourceType.substring('asr_'.length)
          : null;
      final builtinIdx = cache.sourceType.startsWith('builtin_')
          ? int.tryParse(cache.sourceType.substring('builtin_'.length))
          : null;
      variants.add(SubtitleVariant(
        id: id,
        kind: SubtitleVariantKind.translated,
        sourceType: cache.sourceType,
        asrModelId: asrModelId,
        builtinTrackIndex: builtinIdx,
        translationVariantKey: cache.variantKey,
        translationLabel: cache.variantLabel,
        targetLang: cache.targetLang,
        label: SubtitleVariant.translatedLabel(
          translationLabel: cache.variantLabel,
          targetLang: cache.targetLang,
        ),
        badge: SubtitleVariant.sourceBadge(cache.sourceType),
        entries: cache.entries,
        createdAt: cache.createdAt,
      ));
    }

    // 原字幕按模型由小到大（清单顺序），译文按生成时间由新到旧
    final originals = variants
        .where((v) => v.kind == SubtitleVariantKind.asrOriginal)
        .toList()
      ..sort((a, b) => _modelWeight(b.asrModelId ?? '')
          .compareTo(_modelWeight(a.asrModelId ?? '')));
    final translated = variants
        .where((v) => v.kind == SubtitleVariantKind.translated)
        .toList()
      ..sort((a, b) => (b.createdAt ?? '').compareTo(a.createdAt ?? ''));
    return [...originals, ...translated];
  }

  static int _modelWeight(String modelId) {
    final idx = availableModels.indexWhere((m) => m.id == modelId);
    return idx < 0 ? -1 : idx;
  }
}
