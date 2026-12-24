import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:polyflix_player/subtitle/translation/local_translation_engine.dart';
import 'package:polyflix_player/subtitle/translation/translation_engine.dart';

Response _chatResponse(String content) => Response.bytes(
      utf8.encode(jsonEncode({
        'choices': [
          {'message': {'role': 'assistant', 'content': content}},
        ],
      })),
      200,
      headers: {'Content-Type': 'application/json'},
    );

void main() {
  group('LocalTranslationEngine prompt & endpoint', () {
    test('uses full Chinese language names required by Hy-MT3', () {
      final single = LocalTranslationEngine.buildPrompt(
        lines: ['Hello there.'],
        targetLanguage: 'zh-Hans',
      );
      expect(single, contains('简体中文'));
      expect(single, isNot(contains('zh-Hans')));
      expect(single, isNot(contains('请结合背景信息')));
      expect(single, contains('Hello there.'));

      final ja = LocalTranslationEngine.buildPrompt(
        lines: ['Hello there.'],
        targetLanguage: 'ja',
      );
      expect(ja, contains('日语'));
    });

    test('injects sanitized video title as background context', () {
      final withTitle = LocalTranslationEngine.buildPrompt(
        lines: ['Run!'],
        targetLanguage: 'zh-Hans',
        contextTitle: '[DBD-Raws][秒速5厘米][2160p][HEVC].mkv',
      );
      expect(withTitle, contains('*【背景信息】*'));
      expect(withTitle, contains('秒速5厘米'));
      expect(withTitle, isNot(contains('2160p')));
      expect(withTitle, isNot(contains('DBD-Raws')));

      // 哈希串/录制前缀不满足片名门禁，不应注入背景信息
      final noContext = LocalTranslationEngine.buildPrompt(
        lines: ['Run!'],
        targetLanguage: 'zh-Hans',
        contextTitle: 'VID_20250625_184041.mp4',
      );
      expect(noContext, isNot(contains('背景信息')));
    });

    test('batch prompt asks for line-aligned output without numbering', () {
      final prompt = LocalTranslationEngine.buildPrompt(
        lines: ['Hello.', 'Goodbye.'],
        targetLanguage: 'en',
      );
      expect(prompt, contains('严格保持行数与顺序一致'));
      expect(prompt, contains('Hello.\nGoodbye.'));
    });

    test('normalizeEndpoint handles common local service address forms', () {
      expect(LocalTranslationEngine.normalizeEndpoint(''), '');
      expect(
        LocalTranslationEngine.normalizeEndpoint('http://127.0.0.1:8080'),
        'http://127.0.0.1:8080/v1',
      );
      expect(
        LocalTranslationEngine.normalizeEndpoint('http://127.0.0.1:8080/v1/'),
        'http://127.0.0.1:8080/v1',
      );
      expect(
        LocalTranslationEngine.normalizeEndpoint(
          'http://127.0.0.1:8080/v1/chat/completions',
        ),
        'http://127.0.0.1:8080/v1',
      );
    });

    test('configurationError guides user when nothing is configured', () {
      final engine = LocalTranslationEngine();
      expect(engine.isConfigured, isFalse);
      expect(engine.configurationError, contains('导入'));
    });
  });

  group('LocalTranslationEngine HTTP translation', () {
    test('testConnection returns translated result', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/v1/chat/completions');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['messages'][0]['content'], contains('Hello'));
        expect(body['temperature'], 0.7);
        return _chatResponse('你好');
      });
      final engine = LocalTranslationEngine(
        endpoint: 'http://127.0.0.1:18089/v1',
        httpClient: client,
      );
      expect(await engine.testConnection(), '你好');
      engine.close();
    });

    test('batch output aligned by line count', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return _chatResponse('你好。\n再见！');
      });
      final engine = LocalTranslationEngine(
        endpoint: 'http://127.0.0.1:18089/v1',
        httpClient: client,
      );
      final result = await engine.translateBatch(
        texts: ['Hello.', 'Goodbye!'],
        targetLanguage: 'zh-Hans',
      );
      expect(result, ['你好。', '再见！']);
      expect(calls, 1);
      engine.close();
    });

    test('strips stray backticks and numbering from output', () async {
      final client = MockClient((request) async => _chatResponse('1. `你好。`\n2. `再见！`'));
      final engine = LocalTranslationEngine(
        endpoint: 'http://127.0.0.1:18089/v1',
        httpClient: client,
      );
      final result = await engine.translateBatch(
        texts: ['Hello.', 'Goodbye!'],
        targetLanguage: 'zh-Hans',
      );
      expect(result, ['你好。', '再见！']);
      engine.close();
    });

    test('falls back to per-line translation when batch line count mismatches', () async {
      final prompts = <String>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        prompts.add(body['messages'][0]['content'] as String);
        if (prompts.length == 1) {
          return _chatResponse('只返回了一行');
        }
        return _chatResponse(prompts.last.contains('Alpha') ? '阿尔法' : '贝塔');
      });
      final engine = LocalTranslationEngine(
        endpoint: 'http://127.0.0.1:18089/v1',
        httpClient: client,
      );
      final result = await engine.translateBatch(
        texts: ['Alpha', 'Beta'],
        targetLanguage: 'zh-Hans',
      );
      expect(result, ['阿尔法', '贝塔']);
      expect(prompts.length, 3); // 1 次批量 + 2 次逐条
      engine.close();
    });

    test('surfaces server error message in TranslationException', () async {
      final client = MockClient(
        (_) async => Response(
          jsonEncode({'error': {'message': 'model not loaded'}}),
          500,
        ),
      );
      final engine = LocalTranslationEngine(
        endpoint: 'http://127.0.0.1:18089/v1',
        httpClient: client,
      );
      await expectLater(
        engine.translateBatch(texts: ['Hi'], targetLanguage: 'zh-Hans'),
        throwsA(
          isA<TranslationException>().having(
            (e) => e.message,
            'message',
            contains('model not loaded'),
          ),
        ),
      );
      engine.close();
    });
  });
}
