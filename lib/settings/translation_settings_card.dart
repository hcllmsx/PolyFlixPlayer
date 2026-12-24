/// 设置页 - AI 字幕翻译设置组件。
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../subtitle/translation/llama_engine_pack.dart';
import '../subtitle/translation/llama_server_session.dart';
import '../subtitle/translation/local_translation_engine.dart';
import '../subtitle/translation/translation_engine.dart';
import '../subtitle/translation/translation_model_manager.dart';
import '../subtitle/translation/translation_service.dart';
import '../utils/app_snack_bar.dart';
import '../utils/native_file_helper.dart';
import '../utils/platform_utils.dart';
import 'app_settings.dart';

class TranslationSettingsCard extends StatefulWidget {
  const TranslationSettingsCard({super.key});

  @override
  State<TranslationSettingsCard> createState() => _TranslationSettingsCardState();
}

class _TranslationSettingsCardState extends State<TranslationSettingsCard> {
  late TextEditingController _baiduAppIdCtrl;
  late TextEditingController _baiduSecretKeyCtrl;

  late TextEditingController _azureKeyCtrl;
  late TextEditingController _azureRegionCtrl;

  late TextEditingController _localEndpointCtrl;

  bool _obscureBaiduSecret = true;
  bool _obscureAzureKey = true;

  bool _testingConnection = false;

  bool _importingModel = false;
  bool _importingEngine = false;
  List<TranslationModelInfo> _localModels = const [];
  List<LlamaEnginePack> _enginePacks = const [];

  String _currentConfigFingerprint() {
    if (aiTranslationMode.value == 'local') {
      if (aiLocalSubMode.value == 'endpoint') {
        return 'local:endpoint:${LocalTranslationEngine.normalizeEndpoint(_localEndpointCtrl.text)}';
      }
      return 'local:auto:${aiLocalModelFile.value}:${aiLocalForceCpu.value}';
    }
    final provider = aiTranslationProvider.value;
    if (provider == 'baidu') {
      return 'baidu:${aiBaiduModelType.value}:${_baiduAppIdCtrl.text.trim()}:${_baiduSecretKeyCtrl.text.trim()}';
    } else if (provider == 'azure') {
      return 'azure:${_azureKeyCtrl.text.trim()}:${_azureRegionCtrl.text.trim()}:${aiAzureEndpoint.value.trim()}';
    }
    return '';
  }

  bool _checkIfInUse() {
    final fp = _currentConfigFingerprint();
    final verified = aiTranslationVerifiedEngineKey.value;
    return fp.isNotEmpty && verified.isNotEmpty && fp == verified;
  }

  @override
  void initState() {
    super.initState();
    _baiduAppIdCtrl = TextEditingController(text: aiBaiduAppId.value);
    _baiduSecretKeyCtrl = TextEditingController(text: aiBaiduSecretKey.value);

    _azureKeyCtrl = TextEditingController(text: aiAzureKey.value);
    _azureRegionCtrl = TextEditingController(
      text: aiAzureRegion.value.isNotEmpty ? aiAzureRegion.value : 'eastasia',
    );

    _localEndpointCtrl = TextEditingController(text: aiLocalEndpoint.value);
    _refreshLocalAssets();
  }

  Future<void> _refreshLocalAssets() async {
    final models = await TranslationModelManager.instance.resolveModels();
    final packs = await LlamaEnginePackManager.instance.resolveAll();
    if (!mounted) return;
    // 已选模型被删除时自动回落到最近导入的一个
    if (aiLocalModelFile.value.isNotEmpty &&
        !models.any((m) => m.fileName == aiLocalModelFile.value)) {
      await setAiLocalModelFile(
        models.isNotEmpty ? models.first.fileName : '',
      );
    } else if (aiLocalModelFile.value.isEmpty && models.isNotEmpty) {
      await setAiLocalModelFile(models.first.fileName);
    }
    if (!mounted) return;
    setState(() {
      _localModels = models;
      _enginePacks = packs;
    });
  }

  @override
  void dispose() {
    _baiduAppIdCtrl.dispose();
    _baiduSecretKeyCtrl.dispose();
    _azureKeyCtrl.dispose();
    _azureRegionCtrl.dispose();
    _localEndpointCtrl.dispose();
    super.dispose();
  }

  void _saveBaidu() {
    setState(() {});
    setAiBaiduCredentials(
      appId: _baiduAppIdCtrl.text.trim(),
      secretKey: _baiduSecretKeyCtrl.text.trim(),
    );
  }

  void _saveAzure() {
    setState(() {});
    setAiAzureCredentials(
      key: _azureKeyCtrl.text.trim(),
      region: _azureRegionCtrl.text.trim().isNotEmpty
          ? _azureRegionCtrl.text.trim()
          : 'eastasia',
      endpoint: '',
    );
  }

  void _saveLocal() {
    setState(() {});
    setAiLocalEndpoint(_localEndpointCtrl.text.trim());
  }

  Future<void> _testConnection() async {
    // 先保存当前输入
    _saveBaidu();
    _saveAzure();
    _saveLocal();

    setState(() => _testingConnection = true);
    final engine = TranslationService.instance.getActiveEngine();

    try {
      final result = await engine.testConnection();
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: Colors.green),
              SizedBox(width: 8),
              Text('测试连接成功', style: TextStyle(fontSize: 17)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('测试引擎：${engine.displayName}', style: const TextStyle(fontSize: 13.5)),
              const SizedBox(height: 8),
              const Text('测试原文："Hello"', style: TextStyle(fontSize: 13.5)),
              const SizedBox(height: 4),
              Text('翻译结果："$result"', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('确定'),
            ),
          ],
        ),
      );
      final currentFp = _currentConfigFingerprint();
      await setAiTranslationVerifiedEngineKey(currentFp);
      if (mounted) setState(() {});
    } catch (e) {
      await setAiTranslationVerifiedEngineKey('');
      if (mounted) setState(() {});
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.error_outline_rounded, color: Colors.redAccent),
              SizedBox(width: 8),
              Text('测试连接失败', style: TextStyle(fontSize: 17)),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('测试引擎：${engine.displayName}', style: const TextStyle(fontSize: 13.5)),
                const SizedBox(height: 10),
                const Text('错误信息：', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: SelectableText(
                    '$e',
                    style: const TextStyle(fontSize: 12.5, color: Colors.redAccent),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('排查建议：', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(
                  engine.id == 'local'
                      ? (aiLocalSubMode.value == 'endpoint'
                          ? '1. 请确认服务已启动，且地址形如 http://127.0.0.1:8080/v1（需以 /v1 结尾）。\n'
                              '2. 服务端需已加载翻译模型（推荐 Hy-MT3 GGUF），llama-server 请加 --jinja。\n'
                              '3. 手机连电脑时请使用电脑局域网 IP，且服务端需监听 0.0.0.0 并放行防火墙。'
                          : '1. 请先导入 Hy-MT3 GGUF 模型与 llama.cpp 引擎包（含 llama-server.exe）。\n'
                              '2. 首次加载 1.8B 模型需要几秒，请稍候重试；CPU 推理速度较慢属正常现象。\n'
                              '3. GPU 引擎包驱动异常时可在设置中勾选「强制使用 CPU 推理」。')
                      : engine.id == 'baidu'
                          ? (aiBaiduModelType.value == 'llm'
                              ? '1. 请确认在百度翻译开放平台已开通【大模型文本翻译】服务（每月赠送 100 万字符）。\n2. 请确认填写的是【开发者信息】页面的 APP ID 和 密钥。\n3. 请检查本地网络连接。'
                              : '1. 请确认在百度翻译开放平台已开通【通用文本翻译】服务。\n2. 请确认填写的是【开发者信息】页面的 APP ID 和 密钥。\n3. 请检查本地网络连接。')
                          : '1. 请确认【位置/区域】与 Azure 控制台一致（如 eastasia）。\n2. 请确认密钥正确复制完整。\n3. 请检查本地网络连接。',
                  style: const TextStyle(fontSize: 12, height: 1.45),
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('我知道了'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _testingConnection = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([
        aiTranslationEnabled,
        aiTranslationTargetLang,
        aiTranslationMode,
        aiTranslationProvider,
        aiBaiduModelType,
        aiLocalModelFile,
        aiLocalForceCpu,
        aiLocalSubMode,
        aiTranslationVerifiedEngineKey,
      ]),
      builder: (context, _) {
        final isEnabled = aiTranslationEnabled.value;
        final targetLang = aiTranslationTargetLang.value;
        final mode = aiTranslationMode.value;
        final provider = aiTranslationProvider.value;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 翻译开关
            SwitchListTile(
              secondary: Icon(
                Icons.translate_rounded,
                color: scheme.primary,
              ),
              title: const Text('启用 AI 字幕翻译'),
              subtitle: const Text('支持翻译视频内置字幕或 AI 识别字幕为目标语言。'),
              value: isEnabled,
              onChanged: (val) => setAiTranslationEnabled(val),
            ),
            if (isEnabled) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. 目标语言优先配置
                    Text(
                      '翻译目标语言',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.6),
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: targetLang,
                          focusColor: Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          items: TranslationLanguage.supportedLanguages.map((lang) {
                            return DropdownMenuItem<String>(
                              value: lang.code,
                              child: Text(
                                '${lang.name} [${lang.code}]',
                                style: const TextStyle(fontSize: 13.5),
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) setAiTranslationTargetLang(val);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 2. 翻译方式单选 (本地模型 vs 在线 API)
                    Text(
                      '翻译引擎方式',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment<String>(
                            value: 'online',
                            icon: Icon(Icons.cloud_outlined, size: 18),
                            label: Text('在线 API'),
                          ),
                          ButtonSegment<String>(
                            value: 'local',
                            icon: Icon(Icons.memory_rounded, size: 18),
                            label: Text('本地模型'),
                          ),
                        ],
                        selected: {mode},
                        onSelectionChanged: (set) {
                          setAiTranslationMode(set.first);
                        },
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 3. 分支：本地模型
                    if (mode == 'local') ...[
                      _buildLocalModeSection(scheme),
                    ] else ...[
                      // 4. 分支：在线 API (百度 / 微软)
                      _buildOnlineModeSection(scheme, provider),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildLocalModeSection(ColorScheme scheme) {
    final subMode = aiLocalSubMode.value;
    final isEndpoint = subMode == 'endpoint';
    final isDesktop = isDesktopPlatform;
    final selectedModel = aiLocalModelFile.value;
    final hasModel = _localModels.any((m) => m.fileName == selectedModel);
    final hasEngine = _enginePacks.isNotEmpty;
    final ready = isEndpoint
        ? LocalTranslationEngine.normalizeEndpoint(_localEndpointCtrl.text).isNotEmpty
        : hasModel && hasEngine;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.memory_rounded, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Text(
                '本地离线翻译（Hy-MT3 GGUF）',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '完全离线、无需 API 密钥。推荐腾讯混元 Hy-MT3-1.8B-GGUF（Q8_0 近无损约 1.8GB，'
            'Q4_K_M 更轻快约 1.2GB）。选择下方运行方式后开始配置：',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),

          // 本地运行方式二选一，与在线 API 的「百度 / Azure」同级
          Text(
            '本地运行方式',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('导入模型自动运行'),
                selected: !isEndpoint,
                onSelected: (sel) async {
                  if (sel) await setAiLocalSubMode('auto');
                },
              ),
              ChoiceChip(
                label: const Text('连接已有服务'),
                selected: isEndpoint,
                onSelected: (sel) async {
                  if (sel) await setAiLocalSubMode('endpoint');
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isEndpoint) ...[
                  _buildLocalEndpointForm(scheme),
                ] else ...[
                  _buildLocalAutoForm(
                    scheme,
                    isDesktop: isDesktop,
                    hasModel: hasModel,
                    hasEngine: hasEngine,
                    selectedModel: selectedModel,
                  ),
                ],
                const SizedBox(height: 14),
                _buildTestButton(
                  enabled: ready,
                  isInUse: _checkIfInUse(),
                  disabledLabel: isEndpoint ? '请先填写服务地址' : '请先导入模型与引擎包',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocalAutoForm(
    ColorScheme scheme, {
    required bool isDesktop,
    required bool hasModel,
    required bool hasEngine,
    required String selectedModel,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '由应用按需自动启动 llama-server 并加载模型，闲置 3 分钟自动关闭（Windows 桌面端）。',
          style: TextStyle(
            fontSize: 12,
            height: 1.45,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),

        // 1. 模型选择
        Text(
          '翻译模型（GGUF）',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        if (_localModels.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Text(
              '尚未导入 GGUF 模型',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: hasModel ? selectedModel : _localModels.first.fileName,
                focusColor: Colors.transparent,
                items: _localModels.map((m) {
                  return DropdownMenuItem<String>(
                    value: m.fileName,
                    child: Text(
                      '${m.displayName} · ${m.sizeLabel}',
                      style: const TextStyle(fontSize: 12.5),
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setAiLocalModelFile(val);
                  }
                },
              ),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _importingModel ? null : _importLocalModel,
              icon: _importingModel
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.file_upload_outlined, size: 16),
              label: Text(_importingModel ? '导入中…' : '导入 GGUF 模型'),
            ),
            TextButton.icon(
              onPressed: () => NativeFileHelper.openDirectory(
                Directory(
                  '${NativeFileHelper.appDataDir().path}'
                  '${Platform.pathSeparator}models'
                  '${Platform.pathSeparator}translation',
                ),
              ),
              icon: const Icon(Icons.folder_open_outlined, size: 16),
              label: const Text('模型目录'),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // 2. 引擎包（仅 Windows 桌面端需要自动拉起 llama-server）
        if (isDesktop) ...[
          Text(
            '本地运行引擎（llama.cpp）',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hasEngine
                ? '已安装：${_enginePacks.map((p) => p.displayName).join('、')}'
                : '未安装引擎包：导入 llama.cpp 官方 Windows 预编译包即可自动启动',
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _importingEngine ? null : _importLlamaEngine,
                icon: _importingEngine
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.archive_outlined, size: 16),
                label: Text(_importingEngine ? '解压中…' : '导入引擎包'),
              ),
              TextButton.icon(
                onPressed: () => NativeFileHelper.openDirectory(
                  LlamaEnginePackManager.instance.engineRootDir(),
                ),
                icon: const Icon(Icons.folder_open_outlined, size: 16),
                label: const Text('引擎目录'),
              ),
            ],
          ),
          if (hasEngine)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('强制使用 CPU 推理', style: TextStyle(fontSize: 12.5)),
              subtitle: Text(
                'GPU 引擎包驱动异常时勾选，加 -ngl 0 回退 CPU',
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
              value: aiLocalForceCpu.value,
              onChanged: (val) {
                setAiLocalForceCpu(val ?? false);
              },
            ),
          const SizedBox(height: 8),
          Text(
            '模型获取：ModelScope 搜索 Tencent-Hunyuan/Hy-MT3-1.8B-GGUF；'
            '引擎包：llama.cpp GitHub Releases 的 Pre-releases（b 开头标签，如 b13683）中下载 '
            'llama-bXXXXX-bin-win-cpu-x64.zip（26MB，纯 CPU）或 '
            'llama-bXXXXX-bin-win-vulkan-x64.zip（30MB，显卡加速），v1.x 正式版不含二进制。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ] else
          Text(
            '自动拉起仅支持 Windows 桌面端，移动端请切换为「连接已有服务」。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _buildLocalEndpointForm(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '连接自行启动的 OpenAI 兼容翻译服务，软件内无需导入 GGUF 模型或 llama.cpp 引擎包。',
          style: TextStyle(
            fontSize: 12,
            height: 1.45,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _localEndpointCtrl,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            labelText: '本地服务地址',
            hintText: '如 http://127.0.0.1:8080/v1',
            border: const OutlineInputBorder(),
            suffixIcon: _localEndpointCtrl.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear, size: 16),
                    onPressed: () {
                      _localEndpointCtrl.clear();
                      _saveLocal();
                    },
                  )
                : null,
          ),
          onChanged: (_) => _saveLocal(),
        ),
        const SizedBox(height: 8),
        Text(
          '服务需已加载翻译模型（推荐 Hy-MT3 GGUF）并支持 /v1/chat/completions，'
          'llama-server 启动时请加 --jinja。手机连电脑时填电脑局域网 IP'
          '（如 http://192.168.1.10:8080/v1），服务端需以 --host 0.0.0.0 启动并放行防火墙。',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildTestButton({
    required bool enabled,
    required bool isInUse,
    String disabledLabel = '测试并使用',
  }) {
    return Builder(
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final active = enabled && isInUse;
        return FilledButton.tonal(
          style: active
              ? FilledButton.styleFrom(
                  backgroundColor: isDark
                      ? const Color(0xFF1B382B)
                      : const Color(0xFFE8F5E9),
                  foregroundColor: isDark
                      ? const Color(0xFF81C784)
                      : const Color(0xFF2E7D32),
                  side: BorderSide(
                    color: isDark
                        ? const Color(0xFF388E3C).withValues(alpha: 0.6)
                        : const Color(0xFF81C784),
                    width: 1,
                  ),
                )
              : null,
          onPressed: (!enabled || _testingConnection) ? null : _testConnection,
          child: _testingConnection
              ? const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text('正在测试...'),
                  ],
                )
              : !enabled
                  ? Text(disabledLabel)
                  : Text(active ? '使用中...' : '测试并使用'),
        );
      },
    );
  }

  Future<void> _importLocalModel() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: '选择本地翻译 GGUF 模型',
      type: FileType.custom,
      allowedExtensions: ['gguf'],
    );
    final path = picked?.path;
    if (path == null || !mounted) return;

    setState(() => _importingModel = true);
    // 切换模型后需要重启自动拉起的 llama-server
    await LlamaServerSession.shutdownAny();
    final result =
        await TranslationModelManager.instance.importModelFile(path);
    if (!mounted) return;
    await _refreshLocalAssets();
    if (!mounted) return;
    setState(() => _importingModel = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(buildSnackBar(context, content: Text(result.message)));
  }

  Future<void> _importLlamaEngine() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: '选择 llama.cpp Windows 引擎包（zip）',
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    final path = picked?.path;
    if (path == null || !mounted) return;

    setState(() => _importingEngine = true);
    await LlamaServerSession.shutdownAny();
    final result =
        await LlamaEnginePackManager.instance.importFromZip(path);
    if (!mounted) return;
    await _refreshLocalAssets();
    if (!mounted) return;
    setState(() => _importingEngine = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(buildSnackBar(context, content: Text(result.message)));
  }

  Widget _buildOnlineModeSection(ColorScheme scheme, String provider) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 供应商单选
        Text(
          '在线服务提供商',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('百度翻译'),
              selected: provider == 'baidu',
              onSelected: (sel) async {
                if (sel) {
                  await setAiTranslationProvider('baidu');
                }
              },
            ),
            ChoiceChip(
              label: const Text('微软 Azure 翻译'),
              selected: provider == 'azure',
              onSelected: (sel) async {
                if (sel) {
                  await setAiTranslationProvider('azure');
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 表单区
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.25),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (provider == 'baidu') ...[
                _buildBaiduForm(scheme),
              ] else ...[
                _buildAzureForm(scheme),
              ],
              const SizedBox(height: 14),
              _buildTestButton(enabled: true, isInUse: _checkIfInUse()),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBaiduForm(ColorScheme scheme) {
    final currentModelType = aiBaiduModelType.value;
    final isLlm = currentModelType == 'llm';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.vpn_key_outlined, size: 16),
            const SizedBox(width: 6),
            Text(
              '百度翻译 API 配置',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // 模式切换：大模型翻译 (LLM) vs 通用翻译 (NMT)
        Text(
          '翻译模式',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              showCheckmark: false,
              label: const Text('大模型'),
              selected: isLlm,
              onSelected: (sel) {
                if (sel) {
                  setAiBaiduModelType('llm');
                }
              },
            ),
            ChoiceChip(
              showCheckmark: false,
              label: const Text('传统'),
              selected: !isLlm,
              onSelected: (sel) {
                if (sel) {
                  setAiBaiduModelType('nmt');
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _baiduAppIdCtrl,
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'APP ID',
            hintText: '百度翻译开放平台「开发者信息」中的 APP ID',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => _saveBaidu(),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _baiduSecretKeyCtrl,
          obscureText: _obscureBaiduSecret,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            labelText: '密钥',
            hintText: '百度翻译开放平台「开发者信息」中的密钥',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: Icon(
                _obscureBaiduSecret ? Icons.visibility_off : Icons.visibility,
                size: 18,
              ),
              onPressed: () {
                setState(() => _obscureBaiduSecret = !_obscureBaiduSecret);
              },
            ),
          ),
          onChanged: (_) => _saveBaidu(),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isLlm ? Icons.tips_and_updates_outlined : Icons.info_outline,
                size: 14,
                color: scheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isLlm
                      ? '大模型模式：每月赠送 100 万字符免费额度，能结合视频片名推断语境翻译出更生动口语化的字幕。\n请在开放平台开通「大模型文本翻译」，并填写「开发者信息」中的 APP ID 与 密钥即可。'
                      : '通用模式：百度传统机器翻译接口。请确保在开放平台已开通「通用文本翻译」，并填写「开发者信息」中的 APP ID 与 密钥。',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.45,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAzureForm(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.vpn_key_outlined, size: 16),
            const SizedBox(width: 6),
            Text(
              '微软 Azure 翻译服务配置',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _azureKeyCtrl,
          obscureText: _obscureAzureKey,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            labelText: '密钥',
            hintText: '输入 Azure 翻译密钥',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: Icon(
                _obscureAzureKey ? Icons.visibility_off : Icons.visibility,
                size: 18,
              ),
              onPressed: () {
                setState(() => _obscureAzureKey = !_obscureAzureKey);
              },
            ),
          ),
          onChanged: (_) => _saveAzure(),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _azureRegionCtrl,
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(
            isDense: true,
            labelText: '位置/区域',
            hintText: '如：eastasia',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => _saveAzure(),
        ),
        const SizedBox(height: 6),
        Text(
          '提示：请确认「位置/区域」与 Azure 控制台完全一致（默认：eastasia）。',
          style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
