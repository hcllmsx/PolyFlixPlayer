// 设置页 - 翻译引擎与本地运行方式联动回归测试。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polyflix_player/settings/app_settings.dart';
import 'package:polyflix_player/settings/translation_settings_card.dart';
import 'package:polyflix_player/subtitle/translation/local_translation_engine.dart';
import 'package:polyflix_player/subtitle/translation/translation_service.dart';

Widget _card() => const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: TranslationSettingsCard()),
      ),
    );

void main() {
  setUp(() {
    aiTranslationEnabled.value = true;
    aiTranslationMode.value = 'online';
    aiTranslationProvider.value = 'baidu';
    aiBaiduModelType.value = 'nmt';
    aiLocalSubMode.value = 'auto';
    aiLocalEndpoint.value = '';
    aiLocalModelFile.value = '';
    aiLocalForceCpu.value = false;
    // 模拟此前在线 API 已「测试并使用」通过
    aiTranslationVerifiedEngineKey.value = 'baidu:nmt::';
  });

  testWidgets('切换翻译方式时按钮的「使用中」状态不串味', (tester) async {
    await tester.pumpWidget(_card());
    await tester.pumpAndSettle();

    // 在线 API 配置与已验证指纹一致：显示「使用中...」
    expect(find.text('使用中...'), findsOneWidget);

    // 切到本地模型（未导入任何模型/引擎包）：不应沿用在线的「使用中...」
    aiTranslationMode.value = 'local';
    await tester.pumpAndSettle();

    expect(find.text('使用中...'), findsNothing);
    expect(find.text('请先导入 GGUF 模型'), findsOneWidget);

    // 切回在线 API：恢复「使用中...」
    aiTranslationMode.value = 'online';
    await tester.pumpAndSettle();

    expect(find.text('使用中...'), findsOneWidget);
  });

  testWidgets('本地两种运行方式各自独立展示配置', (tester) async {
    aiTranslationMode.value = 'local';
    aiLocalSubMode.value = 'auto';
    aiTranslationVerifiedEngineKey.value = '';
    await tester.pumpWidget(_card());
    await tester.pumpAndSettle();

    // 「导入模型自动运行」分支：只出现模型与引擎包配置
    expect(find.text('导入 GGUF 模型'), findsOneWidget);
    expect(find.text('导入引擎包'), findsOneWidget);
    expect(find.text('本地服务地址'), findsNothing);
    expect(find.text('请先导入 GGUF 模型'), findsOneWidget);

    // 「连接已有服务」分支：只出现服务地址配置
    aiLocalSubMode.value = 'endpoint';
    await tester.pumpAndSettle();

    expect(find.text('导入 GGUF 模型'), findsNothing);
    expect(find.text('导入引擎包'), findsNothing);
    expect(find.text('本地服务地址'), findsOneWidget);
    expect(find.text('请先填写服务地址'), findsOneWidget);

    // 填入地址后按钮可用（先卸载再重建，以重新初始化输入框控制器）
    aiLocalEndpoint.value = 'http://127.0.0.1:8080/v1';
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_card());
    await tester.pumpAndSettle();

    expect(find.text('测试并使用'), findsOneWidget);
  });

  test('本地两种运行方式的引擎配置互不干扰', () {
    aiTranslationMode.value = 'local';
    aiLocalEndpoint.value = 'http://127.0.0.1:8080/v1';
    aiLocalModelFile.value = 'Hy-MT3-1.8B-Q8_0.gguf';

    aiLocalSubMode.value = 'auto';
    final auto = TranslationService.instance.getActiveEngine() as LocalTranslationEngine;
    expect(auto.endpoint, isEmpty);
    expect(auto.modelFile, 'Hy-MT3-1.8B-Q8_0.gguf');

    aiLocalSubMode.value = 'endpoint';
    final endpoint =
        TranslationService.instance.getActiveEngine() as LocalTranslationEngine;
    expect(endpoint.endpoint, 'http://127.0.0.1:8080/v1');
    expect(endpoint.modelFile, isEmpty);
  });
}
