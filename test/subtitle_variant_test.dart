import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:polyflix_player/subtitle/ai_task_manager.dart';
import 'package:polyflix_player/subtitle/subtitle_generator.dart';
import 'package:polyflix_player/subtitle/subtitle_variant.dart';
import 'package:polyflix_player/subtitle/translation/translation_service.dart';
import 'package:polyflix_player/utils/native_file_helper.dart';

void main() {
  group('TranslationService 细粒度版本键', () {
    test('不同本地 GGUF 模型、本地服务与百度模式生成不同版本键', () {
      const base = (
        mode: 'local',
        provider: 'baidu',
        baiduModelType: 'llm',
        localEndpoint: '',
        localModelFile: 'Hy-MT3-1.8B-Q8_0.gguf',
      );
      final key18 = TranslationService.buildVariantKey(
        mode: base.mode,
        provider: base.provider,
        baiduModelType: base.baiduModelType,
        localEndpoint: base.localEndpoint,
        localModelFile: base.localModelFile,
      );
      final key7 = TranslationService.buildVariantKey(
        mode: base.mode,
        provider: base.provider,
        baiduModelType: base.baiduModelType,
        localEndpoint: base.localEndpoint,
        localModelFile: 'Hy-MT3-7B-Q4_K_M.gguf',
      );
      final endpoint = TranslationService.buildVariantKey(
        mode: 'local',
        provider: 'baidu',
        baiduModelType: 'llm',
        localEndpoint: 'http://127.0.0.1:8080',
        localModelFile: '',
      );
      final baiduLlm = TranslationService.buildVariantKey(
        mode: 'online',
        provider: 'baidu',
        baiduModelType: 'llm',
        localEndpoint: '',
        localModelFile: '',
      );
      final baiduNmt = TranslationService.buildVariantKey(
        mode: 'online',
        provider: 'baidu',
        baiduModelType: 'nmt',
        localEndpoint: '',
        localModelFile: '',
      );
      final azure = TranslationService.buildVariantKey(
        mode: 'online',
        provider: 'azure',
        baiduModelType: 'llm',
        localEndpoint: '',
        localModelFile: '',
      );

      expect(key18, 'local:gguf:Hy-MT3-1.8B-Q8_0.gguf');
      expect(key7, isNot(key18));
      expect(endpoint, startsWith('local:endpoint:'));
      expect(endpoint, isNot(key18));
      expect(baiduLlm, 'baidu:llm');
      expect(baiduNmt, 'baidu:nmt');
      expect(azure, 'azure');
      expect(TranslationService.variantDisplayName(key18), contains('Hy-MT3-1.8B-Q8_0'));
      expect(TranslationService.variantDisplayName(baiduLlm), '百度大模型');
      expect(TranslationService.variantDisplayName(baiduNmt), '百度通用');
      expect(TranslationService.variantFileToken(key18),
          isNot(contains(RegExp(r'[:\\/]'))));
    });

    test('同一原文同一语言的不同翻译方式各自独立缓存、互不覆盖', () async {
      final service = TranslationService.instance;
      final sourceKey = r'D:\Mock\VariantTestVideo.mp4';
      const sourceType = 'asr_small';
      const lang = 'zh-Hans';
      final entriesA = [
        const SubtitleEntry(
          start: Duration(seconds: 1),
          end: Duration(seconds: 3),
          text: 'Hello',
          translatedText: '本地译文',
        ),
      ];
      final entriesB = [
        const SubtitleEntry(
          start: Duration(seconds: 1),
          end: Duration(seconds: 3),
          text: 'Hello',
          translatedText: '百度大模型译文',
        ),
      ];
      const keyA = 'local:gguf:Hy-MT3-1.8B-Q8_0.gguf';
      const keyB = 'baidu:llm';

      await service.saveTranslationCache(
        sourceKey: sourceKey,
        sourceType: sourceType,
        targetLang: lang,
        engineId: 'local',
        variantKey: keyA,
        variantLabel: '本地 Hy-MT3-1.8B-Q8_0',
        entries: entriesA,
      );
      await service.saveTranslationCache(
        sourceKey: sourceKey,
        sourceType: sourceType,
        targetLang: lang,
        engineId: 'baidu',
        variantKey: keyB,
        variantLabel: '百度大模型',
        entries: entriesB,
      );

      final loadedA = await service.loadTranslationCache(
        sourceKey: sourceKey,
        sourceType: sourceType,
        targetLang: lang,
        engineId: 'local',
        variantKey: keyA,
      );
      final loadedB = await service.loadTranslationCache(
        sourceKey: sourceKey,
        sourceType: sourceType,
        targetLang: lang,
        engineId: 'baidu',
        variantKey: keyB,
      );
      expect(loadedA?.first.translatedText, '本地译文');
      expect(loadedB?.first.translatedText, '百度大模型译文');

      final caches = await service.listTranslationCaches(sourceKey);
      expect(caches.length, greaterThanOrEqualTo(2));
      expect(
        caches.map((c) => c.variantKey),
        allOf(contains(keyA), contains(keyB)),
      );

      await service.deleteTranslationCache(
        sourceKey: sourceKey,
        sourceType: sourceType,
        targetLang: lang,
        engineId: 'local',
        variantKey: keyA,
      );
      expect(
        await service.loadTranslationCache(
          sourceKey: sourceKey,
          sourceType: sourceType,
          targetLang: lang,
          engineId: 'local',
          variantKey: keyA,
        ),
        isNull,
      );
      expect(
        (await service.loadTranslationCache(
          sourceKey: sourceKey,
          sourceType: sourceType,
          targetLang: lang,
          engineId: 'baidu',
          variantKey: keyB,
        ))
            ?.first
            .translatedText,
        '百度大模型译文',
      );

      // 清理测试残留
      await service.deleteTranslationCache(
        sourceKey: sourceKey,
        sourceType: sourceType,
        targetLang: lang,
        engineId: 'baidu',
        variantKey: keyB,
      );
    });
  });

  group('SubtitleVariant 版本目录与后缀', () {
    test('版本 id 与显示名带识别模型 / 翻译方式 / 目标语言后缀', () {
      expect(SubtitleVariant.asrId('small'), 'ai_asr:small');
      expect(SubtitleVariant.asrLabel('small'), 'AI 原字幕 · Whisper SMALL');
      expect(
        SubtitleVariant.translatedLabel(
          translationLabel: '本地 Hy-MT3-1.8B-Q8_0',
          targetLang: 'zh-Hans',
        ),
        'AI 翻译 · 本地 Hy-MT3-1.8B-Q8_0 → 简体中文',
      );
      expect(SubtitleVariant.sourceBadge('asr_small'), 'Whisper SMALL');
      expect(SubtitleVariant.sourceBadge('builtin_0'), '内置轨 0');
      expect(SubtitleVariant.isAiSubId(SubtitleVariant.asrId('tiny')), isTrue);
      expect(
        SubtitleVariant.isAiSubId(SubtitleVariant.translatedId(
          sourceType: 'asr_small',
          variantKey: 'baidu:llm',
          targetLang: 'en',
        )),
        isTrue,
      );
      expect(SubtitleVariant.isAiSubId('builtin_0'), isFalse);
    });

    test('catalog 同时列出多个识别模型与多种翻译版本', () async {
      final sourceKey = r'D:\Mock\VariantCatalogVideo.mp4';
      final manager = AiTaskManager.instance;
      final service = TranslationService.instance;
      final entries = [
        const SubtitleEntry(
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'Hello',
        ),
      ];
      final translated = [
        const SubtitleEntry(
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: 'Hello',
          translatedText: '你好',
        ),
      ];

      await manager.saveCachedSubtitles(sourceKey, entries, modelId: 'small');
      await manager.saveCachedSubtitles(sourceKey, entries, modelId: 'base');
      await service.saveTranslationCache(
        sourceKey: sourceKey,
        sourceType: 'asr_small',
        targetLang: 'zh-Hans',
        engineId: 'local',
        variantKey: 'local:gguf:Hy-MT3-1.8B-Q8_0.gguf',
        variantLabel: '本地 Hy-MT3-1.8B-Q8_0',
        entries: translated,
      );
      await service.saveTranslationCache(
        sourceKey: sourceKey,
        sourceType: 'asr_small',
        targetLang: 'zh-Hans',
        engineId: 'baidu',
        variantKey: 'baidu:llm',
        variantLabel: '百度大模型',
        entries: translated,
      );

      final variants = await SubtitleVariantCatalog.loadForVideo(sourceKey);
      final ids = variants.map((v) => v.id).toList();
      expect(ids, contains(SubtitleVariant.asrId('small')));
      expect(ids, contains(SubtitleVariant.asrId('base')));
      expect(
        ids,
        contains(SubtitleVariant.translatedId(
          sourceType: 'asr_small',
          variantKey: 'local:gguf:Hy-MT3-1.8B-Q8_0.gguf',
          targetLang: 'zh-Hans',
        )),
      );
      expect(
        ids,
        contains(SubtitleVariant.translatedId(
          sourceType: 'asr_small',
          variantKey: 'baidu:llm',
          targetLang: 'zh-Hans',
        )),
      );
      expect(
        variants
            .where((v) => v.isTranslated)
            .map((v) => v.label)
            .toList(),
        allOf(
          contains('AI 翻译 · 本地 Hy-MT3-1.8B-Q8_0 → 简体中文'),
          contains('AI 翻译 · 百度大模型 → 简体中文'),
        ),
      );

      // 清理测试缓存
      await manager.deleteCachedSubtitles(sourceKey, modelId: 'small');
      await manager.deleteCachedSubtitles(sourceKey, modelId: 'base');
      final dir = NativeFileHelper.desktopSubtitleCacheDir();
      for (final entity in dir.listSync()) {
        if (entity is File &&
            entity.path.contains('VariantCatalogVideo') &&
            entity.path.endsWith('.json')) {
          entity.deleteSync();
        }
      }
    });

    test('生成器 setEntries 记录版本 id，clear 后归零', () {
      final gen = SubtitleGenerator.instance;
      gen.setEntries(
        const [
          SubtitleEntry(
            start: Duration.zero,
            end: Duration(seconds: 1),
            text: 'Hi',
          ),
        ],
        videoPath: r'D:\Mock\VariantGen.mp4',
        modelId: 'small',
        variantId: SubtitleVariant.asrId('small'),
        markCompleted: true,
      );
      expect(gen.entriesVariantId, SubtitleVariant.asrId('small'));
      expect(gen.entriesModelId, 'small');
      gen.clear();
      expect(gen.entriesVariantId, isNull);
    });
  });

  group('AiTask 翻译任务显示名', () {
    test('包含目标语言与具体翻译方式后缀', () {
      final task = AiTask(
        id: 't1',
        videoPath: r'D:\Mock\Task.mp4',
        videoTitle: 'Task',
        modelId: 'asr_small',
        language: 'zh-Hans',
        taskType: AiTaskType.translation,
        targetLanguage: 'zh-Hans',
        sourceType: 'asr_small',
        engineId: 'local',
        variantKey: 'local:gguf:Hy-MT3-1.8B-Q8_0.gguf',
        variantLabel: '本地 Hy-MT3-1.8B-Q8_0',
      );
      expect(
        task.modelDisplayName,
        '识别字幕翻译 → 简体中文 · 本地 Hy-MT3-1.8B-Q8_0',
      );
    });
  });
}
