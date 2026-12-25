/// 官方下载来源指引（语音模型 / 识别引擎 / 翻译模型与引擎）。
///
/// 网盘分享链接已失效并移除，改为引导用户到官方源自行下载：
/// - Whisper 语音模型：Hugging Face `ggerganov/whisper.cpp`（模型清单见
///   `ggml-org/whisper.cpp` 仓库的 `models/` 目录）
/// - Whisper 识别引擎包：`ggml-org/whisper.cpp` GitHub Tags（b 开头的滚动标签，如 b5907）
/// - 本地翻译模型：ModelScope `Tencent-Hunyuan/Hy-MT3-1.8B-GGUF`
/// - 本地翻译引擎包：`ggml-org/llama.cpp` GitHub Tags（b 开头的滚动标签，如 b13710；
///   Windows / Android 均已内置 CPU 引擎，此处为 Windows 可选的 CUDA / Vulkan GPU 引擎包）
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/app_toast.dart';

/// 一条下载来源：名称 + 链接。
class DownloadSourceLink {
  const DownloadSourceLink({required this.name, required this.url});

  /// 来源 / 站点名称（如 `Hugging Face`）。
  final String name;

  /// 页面地址。
  final String url;
}

/// 语音模型（ggml-*.bin）官方仓库（实际文件下载）。
const String kWhisperModelSourceUrl =
    'https://huggingface.co/ggerganov/whisper.cpp';

/// whisper.cpp 官方模型目录说明（模型清单与下载方式索引）。
const String kWhisperModelsPageUrl =
    'https://github.com/ggml-org/whisper.cpp/tree/master/models';

/// 识别引擎包（whisper.cpp 预编译 zip）官方 Tags 页。
const String kWhisperEngineSourceUrl =
    'https://github.com/ggml-org/whisper.cpp/tags';

/// 本地翻译模型（Hy-MT3 GGUF）ModelScope 页面。
const String kHyMt3ModelSourceUrl =
    'https://modelscope.cn/models/Tencent-Hunyuan/Hy-MT3-1.8B-GGUF';

/// 本地翻译引擎包（llama.cpp 预编译 zip）官方 Tags 页。
const String kLlamaCppSourceUrl =
    'https://github.com/ggml-org/llama.cpp/tags';

/// 百度翻译开放平台。
const String kBaiduTranslatePlatformUrl = 'https://fanyi-api.baidu.com/';

/// Azure 门户。
const String kAzurePortalUrl = 'https://portal.azure.com/';

const List<DownloadSourceLink> kWhisperModelSourceLinks = [
  DownloadSourceLink(name: 'Hugging Face 模型仓库', url: kWhisperModelSourceUrl),
  DownloadSourceLink(name: 'GitHub 模型清单', url: kWhisperModelsPageUrl),
];

const List<DownloadSourceLink> kWhisperEngineSourceLinks = [
  DownloadSourceLink(name: 'GitHub Tags', url: kWhisperEngineSourceUrl),
];

const List<DownloadSourceLink> kHyMt3ModelSourceLinks = [
  DownloadSourceLink(name: 'ModelScope', url: kHyMt3ModelSourceUrl),
];

const List<DownloadSourceLink> kLlamaCppSourceLinks = [
  DownloadSourceLink(name: 'GitHub Tags', url: kLlamaCppSourceUrl),
];

const List<DownloadSourceLink> kBaiduPlatformSourceLinks = [
  DownloadSourceLink(name: '百度翻译开放平台', url: kBaiduTranslatePlatformUrl),
];

/// 下载来源提示卡片：标题 + 可选说明 + 可复制 / 可打开的链接行。
class DownloadSourceCard extends StatelessWidget {
  const DownloadSourceCard({
    super.key,
    required this.title,
    this.message,
    required this.links,
    this.margin = const EdgeInsets.fromLTRB(20, 12, 20, 4),
  });

  final String title;
  final String? message;
  final List<DownloadSourceLink> links;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      margin: margin,
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: .35),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_download_outlined, size: 20, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (message != null && message!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    message!,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                for (final link in links) _linkRow(context, scheme, link),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _linkRow(
    BuildContext context,
    ColorScheme scheme,
    DownloadSourceLink link,
  ) {
    final uri = Uri.tryParse(link.url);

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    link.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: scheme.primary),
                  ),
                ),
                const SizedBox(height: 3),
                // 链接很长，按列排 + 最多两行省略，剩下的交给复制按钮
                Text(
                  link.url,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '在浏览器中打开',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.open_in_new_rounded,
              size: 18,
              color: scheme.primary,
            ),
            onPressed: () async {
              if (uri == null) return;
              final ok = await launchUrl(
                uri,
                mode: LaunchMode.externalApplication,
              );
              if (!ok && context.mounted) {
                AppToast.show(context, '打开失败，请复制链接到浏览器里手动打开', isError: true);
              }
            },
          ),
          IconButton(
            tooltip: '复制链接',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.copy_rounded, size: 18),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: link.url));
              AppToast.show(context, '已复制链接，粘贴到浏览器打开即可');
            },
          ),
        ],
      ),
    );
  }
}
