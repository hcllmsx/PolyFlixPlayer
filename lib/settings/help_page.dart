import 'package:flutter/material.dart';

import '../subtitle/engine_pack.dart';
import '../subtitle/translation/llama_engine_pack.dart';
import 'download_source_card.dart';

/// 使用帮助：集中收纳设置页各项功能的说明文字与资源下载指引。
///
/// 设置页只保留选项本身（标题 + 控件），所有解释性文案统一放在这里，
/// 通过设置页右上角的「帮助」进入，全屏展示、像「关于」页一样排版。
class HelpPage extends StatefulWidget {
  const HelpPage({super.key});

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  final Map<String, GlobalKey> _sectionKeys = {};

  GlobalKey _keyFor(String id) =>
      _sectionKeys.putIfAbsent(id, () => GlobalKey());

  void _scrollTo(String id) {
    final ctx = _sectionKeys[id]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: 0.02,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('帮助')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 960) {
            return _buildDesktop(context);
          }
          return _buildCompact(context);
        },
      ),
    );
  }

  Widget _buildDesktop(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            scheme.primaryContainer.withValues(alpha: isDark ? .16 : .34),
            scheme.surface.withValues(alpha: 0),
          ],
          stops: const [0, .5],
        ),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 228, child: _buildToc(scheme)),
                const SizedBox(width: 28),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeaderCard(scheme, isDark),
                      const SizedBox(height: 22),
                      ..._sections.map((s) => _buildSection(scheme, s)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompact(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      children: [
        _buildHeaderCard(scheme, isDark),
        const SizedBox(height: 18),
        ..._sections.map((s) => _buildSection(scheme, s)),
      ],
    );
  }

  Widget _buildHeaderCard(ColorScheme scheme, bool isDark) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF252142), Color(0xFF1C1B27)]
              : const [Color(0xFFF1EEFF), Color(0xFFFFFBFF)],
        ),
        border: Border.all(
          color: scheme.primary.withValues(alpha: isDark ? .24 : .14),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: .8),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.help_outline_rounded,
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '使用帮助',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  '这里集中说明设置页各项功能，以及语音模型、识别引擎、翻译模型与引擎包的官方下载位置。'
                  '设置页只保留选项本身，需要查说明时回到这里即可。',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToc(ColorScheme scheme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text(
              '目录',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: .5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final section in _sections)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _scrollTo(section.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  children: [
                    Icon(section.icon, size: 16, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        section.title,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSection(ColorScheme scheme, _HelpSection section) {
    return Column(
      key: _keyFor(section.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
          child: Row(
            children: [
              Icon(section.icon, size: 19, color: scheme.primary),
              const SizedBox(width: 8),
              Text(
                section.title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        for (final entry in section.entries) _buildEntryCard(scheme, entry),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildEntryCard(ColorScheme scheme, _HelpEntry entry) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entry.title,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          if (entry.body != null) ...[
            const SizedBox(height: 6),
            Text(
              entry.body!,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.55,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          if (entry.points.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final point in entry.points) _buildPoint(scheme, point),
          ],
          if (entry.sources.isNotEmpty)
            DownloadSourceCard(
              title: '官方下载入口',
              links: entry.sources,
              margin: const EdgeInsets.only(top: 10),
            ),
        ],
      ),
    );
  }

  Widget _buildPoint(ColorScheme scheme, String point) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(top: 7, left: 2, right: 9),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: .7),
              shape: BoxShape.circle,
            ),
          ),
          Expanded(
            child: Text(
              point,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.52,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 帮助页小节。
class _HelpSection {
  const _HelpSection({
    required this.id,
    required this.icon,
    required this.title,
    required this.entries,
  });

  final String id;
  final IconData icon;
  final String title;
  final List<_HelpEntry> entries;
}

/// 小节内的一条说明。
class _HelpEntry {
  const _HelpEntry({
    required this.title,
    this.body,
    this.points = const [],
    this.sources = const [],
  });

  final String title;
  final String? body;
  final List<String> points;
  final List<DownloadSourceLink> sources;
}

const List<_HelpSection> _sections = [
  _HelpSection(
    id: 'general',
    icon: Icons.palette_outlined,
    title: '通用与外观',
    entries: [
      _HelpEntry(
        title: '应用外观',
        body: '选择偏好的界面色彩模式：「自动」跟随系统，「浅色」/「深色」固定使用对应配色。',
      ),
    ],
  ),
  _HelpSection(
    id: 'playback',
    icon: Icons.play_circle_outline_rounded,
    title: '播放',
    entries: [
      _HelpEntry(
        title: '记录播放进度',
        body: '退出时记住看到哪儿，下次打开同一个视频继续播放；播放列表卡片上会显示上次看到的位置。',
      ),
      _HelpEntry(title: '短片不记进度', body: '短于所选时长的视频不记录播放进度。'),
      _HelpEntry(title: '窗口适应视频比例（桌面端）', body: '打开视频后把播放窗口调整成该视频的画面比例，尽量减少黑边。'),
      _HelpEntry(
        title: '返回首页的方向（移动端）',
        body: '「跟随系统」按手机方向自动横竖屏；「强制竖屏」回到首页时始终竖屏。播放页仍按视频横竖版自动转屏。',
      ),
    ],
  ),
  _HelpSection(
    id: 'asr',
    icon: Icons.auto_awesome_rounded,
    title: 'AI 语音字幕',
    entries: [
      _HelpEntry(
        title: '启用 AI 字幕识别',
        body: '开启后自动识别音频并生成字幕。当前设备硬件不满足最低要求时不可用；有识别任务正在进行时，任务结束前无法关闭。',
      ),
      _HelpEntry(
        title: '离线语音模型',
        body:
            '模型文件不随安装包提供，需自行下载 ggml-*.bin 后，在设置页点「导入模型」导入，只需导入要用的那一个。'
            '已导入的模型可在「浏览全部模型」中查看、选用或删除。',
        points: [
          '下载位置：whisper.cpp 官方 Hugging Face 仓库 ggerganov/whisper.cpp，按「浏览全部模型」中的文件名下载对应的 ggml-*.bin 文件；官方模型清单与说明见 GitHub 仓库的 models 目录。',
          'Windows 推荐 Large v3 Turbo 或 Medium，配置较低选 Small；Android 推荐 Base，极速选 Tiny，手机算力有限不建议使用更高级别。',
          '纯英文视频选「.en」专用版，同档位更快更准；q5 / q8 量化版占用内存更小、速度稍快。',
          'ggml-*-encoder.mlmodelc.zip 是 Apple 平台（macOS / iOS）的 Core ML 加速包，Windows 与 Android 都用不到，无需下载。',
        ],
        sources: kWhisperModelSourceLinks,
      ),
      _HelpEntry(
        title: '识别引擎（Windows 桌面端）',
        body:
            '模型决定「准不准」，引擎包只决定「快不快」。不装引擎包也能正常识别（内置 CPU 引擎）；'
            '导入 whisper.cpp 官方预编译包后，可用 NVIDIA 显卡（CUDA）或 CPU 加速库提速。',
        points: [
          '下载位置：whisper.cpp 官方 GitHub Tags（b 开头的滚动标签，如 b5907），按「浏览全部引擎」表格中的同名 zip 下载后，用「导入引擎」导入。',
          '纯 CPU 机器可选 whisper-blas-bin-x64.zip（CPU + OpenBLAS）；NVIDIA 显卡按驱动支持的 CUDA 版本选：'
              '在命令提示符运行 nvidia-smi，看右上角「CUDA Version」——显示 12.4 及以上（如 12.8、13.5）选 '
              'CUDA 12.4 包；只显示 11.x 或驱动较旧选 CUDA 11.8 包；低于 11.8 请先更新 NVIDIA 驱动，或改用 CPU 包。',
          '同类型有多个引擎包时，默认使用最近导入的那个；不需要的包可在「引擎目录」中删除。',
          '导入 CUDA 引擎包前请确认显卡驱动较新；识别报错时可打开「强制使用 CPU 识别」排查，无需删除引擎包。',
        ],
        sources: kWhisperEngineSourceLinks,
      ),
      _HelpEntry(
        title: '识别线程数（Windows 桌面端）',
        body: '仅 CPU 识别时生效：「自动」取本机逻辑核心数的一半，并限制在 4~12。使用 GPU 引擎包加速时线程数不生效。',
      ),
      _HelpEntry(
        title: '移动端说明',
        body:
            '移动端采用$kBundledAsrEngineLabel，无需额外导入引擎包；导入语音模型后即可使用，识别线程数锁定为「自动」。',
      ),
    ],
  ),
  _HelpSection(
    id: 'translation',
    icon: Icons.translate_rounded,
    title: 'AI 字幕翻译',
    entries: [
      _HelpEntry(title: '启用 AI 字幕翻译', body: '支持将视频内置字幕或 AI 识别字幕翻译为目标语言。'),
      _HelpEntry(
        title: '本地模型 · 导入模型自动运行',
        body:
            '完全离线、无需 API 密钥。Windows 与 Android（64 位 ARM、Android 9 及以上）'
            '均已内置 CPU 翻译引擎（$kBundledLlamaEngineVersion），只需导入 GGUF 模型。'
            '应用按需自动启动 llama-server 并加载模型，闲置 3 分钟自动关闭。',
        points: [
          '模型获取：设置页「浏览全部模型」列有 Hy-MT3-1.8B / 7B / 30B-A3B 的官方 GGUF 档位与 ModelScope 来源'
              '（手机端只列 1.8B）。1.8B 推荐 Q4_K_M 约 1.2GB 更轻快，Q8_0 近无损约 1.8GB、'
              '8GB 及以上内存机型更稳；下载后用「导入模型」导入。',
          'Windows 端已内置纯 CPU 引擎，导入 GGUF 模型即可使用；内置引擎包含多档 CPU 后端，常见 x64 电脑会自动择优。'
              '如需显卡加速，可到 llama.cpp 官方 GitHub Tags（b 开头的滚动标签，如 b13710）中下载 '
              'llama-bXXXXX-bin-win-vulkan-x64.zip（约 30MB）或 CUDA 版本，再用「导入引擎」导入；'
              'v1.x 正式版标签只含源码与 nightly-tag.txt，没有二进制包。',
          'CUDA 12.4 还是 13.5：在命令提示符运行 nvidia-smi，看右上角「CUDA Version」——'
              '例如显示 12.8 就选 CUDA 12.4 包；显示 13.5 且显卡是 GTX 16 / RTX 20 系及以后，可选 CUDA 13.5 包（体积更小，也可保守用 12.4）；'
              'GTX 10 系及更老的 Pascal 显卡、或不确定驱动版本时一律选 CUDA 12.4。'
              'CUDA 包必须同时下载同版本号的 cudart 运行库并解压到同一文件夹；嫌麻烦可直接用 Vulkan 包（NVIDIA / AMD / Intel 通用）。',
          '导入的 GPU 引擎包驱动异常时，可勾选「强制使用 CPU 推理」（加 -ngl 0 回退内置 CPU 引擎），无需删除引擎包。',
          'Android 端无需导入引擎包（引擎随应用提供，仅 64 位 ARM 设备支持）；32 位 ARM、x86 模拟器或 Android 8 及以下系统请改用「连接已有服务」。',
        ],
        sources: [
          DownloadSourceLink(name: 'ModelScope', url: kHyMt3ModelSourceUrl),
          DownloadSourceLink(name: 'GitHub Tags', url: kLlamaCppSourceUrl),
        ],
      ),
      _HelpEntry(
        title: '本地模型 · 连接已有服务',
        body: '连接自行启动的 OpenAI 兼容翻译服务，软件内无需导入 GGUF 模型或 llama.cpp 引擎包。',
        points: [
          '本地服务地址需以 /v1 结尾，例如 http://127.0.0.1:8080/v1。',
          '服务端需已加载翻译模型（推荐 Hy-MT3 GGUF）并支持 /v1/chat/completions，llama-server 启动时请加 --jinja。',
          '手机连接电脑时填电脑局域网 IP（如 http://192.168.1.10:8080/v1）；服务端需以 --host 0.0.0.0 启动并放行防火墙。',
        ],
      ),
      _HelpEntry(
        title: '在线 API · 百度翻译',
        points: [
          '「大模型」模式：在百度翻译开放平台开通「大模型文本翻译」，每月赠送 100 万字符免费额度，可结合视频片名推断语境，译文更口语化。',
          '「传统」模式：通用机器翻译接口，需在开放平台开通「通用文本翻译」。',
          '两种模式都请填写开放平台「开发者信息」页面的 APP ID 与密钥；「API Key 管理」中生成的 API Key 只能用于大模型接口，无法用于传统接口。',
        ],
        sources: kBaiduPlatformSourceLinks,
      ),
      _HelpEntry(
        title: '在线 API · 微软 Azure 翻译',
        points: [
          '填写 Azure 翻译密钥；「位置/区域」需与 Azure 控制台完全一致（默认 eastasia）。',
          '密钥请完整复制，注意不要多带空格。',
        ],
        sources: [DownloadSourceLink(name: 'Azure 门户', url: kAzurePortalUrl)],
      ),
      _HelpEntry(
        title: '测试并使用',
        body: '配置填写完成后点「测试并使用」测试连通性；只有测试通过且配置未被改动时，按钮才会显示「使用中...」，翻译时才会使用该引擎。',
      ),
    ],
  ),
  _HelpSection(
    id: 'storage',
    icon: Icons.cleaning_services_rounded,
    title: '存储与空间',
    entries: [
      _HelpEntry(
        title: '清理临时缓存',
        body:
            '主要清理 AI 识别产生的临时音频与临时转存文件。已生成的字幕、已下载的模型及播放记录会完整保留，不受影响。'
            '桌面端可点「打开目录」查看缓存位置。',
      ),
    ],
  ),
];
