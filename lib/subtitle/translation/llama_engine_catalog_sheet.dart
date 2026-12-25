/// 全部翻译引擎对照表（llama.cpp 官方预编译包 + 当前使用状态）。
///
/// 与识别引擎包一致：Windows 端已内置 CPU 翻译引擎，表格里列出可另行导入
/// 获得 GPU 加速的官方包（CUDA / Vulkan）；Android 端引擎已随 APK 内置，
/// 只需导入 GGUF 模型。
///
/// 清单按平台过滤：Windows 只展示 Windows 相关包，手机端只展示手机相关项。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../settings/app_settings.dart';
import '../../settings/download_source_card.dart';
import '../../utils/app_toast.dart';
import '../../utils/platform_utils.dart';
import 'llama_engine_pack.dart';

/// 引擎包分组。
enum LlamaEngineGroup {
  winX64('Windows 64 位（x64，绝大多数用户）'),
  winArm64('Windows on ARM64（骁龙 X 等）'),
  cudart('CUDA 配套运行库（下载后与 CUDA 引擎包放同一目录）'),
  android('Android 手机端');

  const LlamaEngineGroup(this.title);

  final String title;

  /// 该分组属于哪个平台：`windows` / `android`。
  String get platform => this == LlamaEngineGroup.android ? 'android' : 'windows';
}

/// 一个翻译引擎包条目的说明信息。
class LlamaEngineCatalogEntry {
  const LlamaEngineCatalogEntry({
    required this.fileName,
    required this.sizeLabel,
    required this.summary,
    required this.group,
    this.recommended = false,
    this.builtin = false,
  });

  /// llama.cpp 官方发布包的原始文件名。
  final String fileName;

  final String sizeLabel;

  /// 说明：适合谁、有什么用。
  final String summary;

  final LlamaEngineGroup group;

  /// 界面加「推荐」标记。
  final bool recommended;

  /// 应用已内置同版本（无需下载导入）。
  final bool builtin;
}

/// 翻译引擎包清单（对应 llama.cpp 官方 b13710 版本的发布产物）。
const List<LlamaEngineCatalogEntry> llamaEngineCatalog = [
  // ---------------- Windows x64 ----------------
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.winX64,
    fileName: 'llama-b13710-bin-win-vulkan-x64.zip',
    sizeLabel: '29.7 MB',
    summary:
        'Windows 64 位 · Vulkan GPU 加速。NVIDIA / AMD / Intel 显卡均可，'
        '导入后自动优先于内置 CPU 引擎使用（约 30MB，体积小）。',
    recommended: true,
  ),
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.winX64,
    fileName: 'llama-b13710-bin-win-cpu-x64.zip',
    sizeLabel: '26.5 MB',
    summary:
        'Windows 64 位 · 纯 CPU。与应用内置 CPU 翻译引擎同版本，'
        '通常无需重复导入；仅在需要独立目录备份时选择。',
  ),
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.winX64,
    fileName: 'llama-b13710-bin-win-cuda-12.4-x64.zip',
    sizeLabel: '374.2 MB',
    summary:
        'Windows 64 位 · NVIDIA 显卡（CUDA 12.4）。N 卡通用档：nvidia-smi 右上角「CUDA Version」显示 12.x、'
        '不确定驱动版本或 GTX 10 系及更早的老卡都选这个；'
        '需同时下载同版本的 cudart 运行库并解压到同一目录。',
    recommended: true,
  ),
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.winX64,
    fileName: 'llama-b13710-bin-win-cuda-13.5-x64.zip',
    sizeLabel: '219.2 MB',
    summary:
        'Windows 64 位 · NVIDIA 显卡（CUDA 13.5）。仅当 nvidia-smi 显示「CUDA Version」13.x 且显卡为 '
        'GTX 16 / RTX 20 系及以后时选（比 12.4 包小约 155MB）；GTX 10 系等 Pascal 老卡不支持。'
        '需同时下载同版本的 cudart 运行库并解压到同一目录。',
  ),
  // ---------------- Windows ARM64 ----------------
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.winArm64,
    fileName: 'llama-b13710-bin-win-cpu-arm64.zip',
    sizeLabel: '14.9 MB',
    summary: 'Windows on ARM64 · 纯 CPU。骁龙 X 等 ARM 版 Windows 用。',
  ),
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.winArm64,
    fileName: 'llama-b13710-bin-win-vulkan-arm64.zip',
    sizeLabel: '19.4 MB',
    summary: 'Windows on ARM64 · Vulkan GPU 加速。ARM 版 Windows 想用显卡加速时选它。',
  ),
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.winArm64,
    fileName: 'llama-b13710-bin-win-cuda-13.5-arm64.zip',
    sizeLabel: '206.8 MB',
    summary:
        'Windows on ARM64 · NVIDIA 显卡（CUDA 13.5）。较少见的组合，'
        '需同时下载同版本的 cudart 运行库。',
  ),
  // ---------------- CUDA 运行库 ----------------
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.cudart,
    fileName: 'cudart-llama-bin-win-cuda-12.4-x64.zip',
    sizeLabel: '373.3 MB',
    summary:
        'CUDA 12.4 运行库，配合 llama-b13710-bin-win-cuda-12.4-x64.zip 使用。'
        '不能单独导入（包内没有 llama-server.exe），请解压到同一文件夹。',
  ),
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.cudart,
    fileName: 'cudart-llama-bin-win-cuda-13.5-x64.zip',
    sizeLabel: '406.6 MB',
    summary:
        'CUDA 13.5 运行库，配合 llama-b13710-bin-win-cuda-13.5-x64.zip 使用。'
        '不能单独导入，请解压到同一文件夹。',
  ),
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.cudart,
    fileName: 'cudart-llama-bin-win-cuda-13.5-arm64.zip',
    sizeLabel: '265.9 MB',
    summary:
        'CUDA 13.5 ARM64 运行库，配合 llama-b13710-bin-win-cuda-13.5-arm64.zip 使用。'
        '不能单独导入，请解压到同一文件夹。',
  ),
  // ---------------- Android ----------------
  LlamaEngineCatalogEntry(
    group: LlamaEngineGroup.android,
    fileName: 'llama-b13710-bin-android-arm64.tar.gz',
    sizeLabel: '84.9 MB',
    summary:
        'Android 64 位 ARM · 应用已内置同版本引擎（Android 9 及以上），'
        '无需下载或导入；导入 GGUF 模型即可使用。',
    builtin: true,
  ),
];

/// 当前平台可见的翻译引擎条目：Windows 只列 Windows 包，Android 只列 Android 项。
List<LlamaEngineCatalogEntry> llamaEnginesForPlatform() {
  final platform = Platform.isAndroid ? 'android' : 'windows';
  return llamaEngineCatalog.where((e) => e.group.platform == platform).toList();
}

class LlamaEngineCatalogSheet extends StatefulWidget {
  const LlamaEngineCatalogSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const LlamaEngineCatalogSheet(),
    );
  }

  @override
  State<LlamaEngineCatalogSheet> createState() =>
      _LlamaEngineCatalogSheetState();
}

class _LlamaEngineCatalogSheetState extends State<LlamaEngineCatalogSheet> {
  LlamaEnginePack? _preferred;
  bool _loading = true;
  String? _hoveredFileName;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final preferred = await LlamaEnginePackManager.instance.resolvePreferred(
      allowGpu: !aiLocalForceCpu.value,
    );
    if (!mounted) return;
    setState(() {
      _preferred = preferred;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entries = llamaEnginesForPlatform();
    final groups = <LlamaEngineGroup>[];
    for (final e in entries) {
      if (!groups.contains(e.group)) groups.add(e.group);
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: [
                Icon(Icons.developer_board_rounded, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '全部翻译引擎',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 20),
              shrinkWrap: true,
              children: [
                _statusCard(scheme),
                DownloadSourceCard(
                  title: '引擎包下载来源',
                  message:
                      '请到 llama.cpp 官方 GitHub Release（b13710）或 Tags 页面，'
                      '下载与下表同名的 zip 压缩包，再用设置页的「导入引擎」导入。'
                      'CUDA 包还需同时下载对应的 cudart 运行库，解压到同一文件夹后一起使用。'
                      'CUDA 版本按显卡驱动选：运行 nvidia-smi 看右上角「CUDA Version」——'
                      '显示 13.x 且为 GTX 16 / RTX 20 系及以后可选 CUDA 13.5，显示 12.x 或老卡（GTX 10 系及更早）选 CUDA 12.4；'
                      '不确定就用 Vulkan 包。',
                  links: kLlamaCppEngineSourceLinks,
                ),
                _columnHeader(scheme),
                for (final group in groups) ...[
                  _groupHeader(scheme, group.title),
                  for (final e in entries.where((e) => e.group == group))
                    _row(scheme, e),
                ],
                _footerNote(scheme),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusCard(ColorScheme scheme) {
    String text;
    if (_loading) {
      text = '正在检查已安装的引擎包…';
    } else if (_preferred == null) {
      text = Platform.isAndroid
          ? '当前设备不支持内置翻译引擎（仅 64 位 ARM、Android 9 及以上）。'
          : '未找到可用的翻译引擎。';
    } else {
      text = '当前使用：${_preferred!.displayName}';
      if (Platform.isWindows && !_preferred!.bundled) {
        text += '（用户导入的引擎包优先于内置 CPU 引擎）';
      }
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupHeader(ColorScheme scheme, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: scheme.primary,
        ),
      ),
    );
  }

  Widget _columnHeader(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '文件名 / 说明',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant.withValues(alpha: .8),
              ),
            ),
          ),
          Text(
            '体积',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant.withValues(alpha: .8),
            ),
          ),
        ],
      ),
    );
  }

  Widget _copyButton(String fileName) {
    return IconButton(
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 26, minHeight: 22),
      icon: const Icon(Icons.copy_rounded, size: 15),
      tooltip: '复制文件名',
      onPressed: () {
        Clipboard.setData(ClipboardData(text: fileName));
        AppToast.show(context, '已复制 $fileName');
      },
    );
  }

  Widget _row(ColorScheme scheme, LlamaEngineCatalogEntry entry) {
    final hovered = _hoveredFileName == entry.fileName || !isDesktopPlatform;
    final alpha = entry.builtin ? .7 : 1.0;

    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredFileName = entry.fileName),
      onExit: (_) => setState(() {
        if (_hoveredFileName == entry.fileName) _hoveredFileName = null;
      }),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: SelectableText(
                          entry.fileName,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontFamily: 'Consolas',
                            fontFamilyFallback: const ['Menlo', 'monospace'],
                            fontWeight: entry.recommended
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: scheme.onSurface.withValues(alpha: alpha),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 26,
                        height: 22,
                        child: hovered ? _copyButton(entry.fileName) : null,
                      ),
                      if (entry.recommended) ...[
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: .14),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '推荐',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ],
                      if (entry.builtin) ...[
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: .14),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            '已内置',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: Colors.green,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    entry.summary,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: scheme.onSurfaceVariant.withValues(alpha: alpha),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              entry.sizeLabel,
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant.withValues(alpha: alpha),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footerNote(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Text(
        Platform.isAndroid
            ? '提示：Android 端翻译引擎随应用内置，无需导入引擎包；'
                  '导入 GGUF 模型即可使用。'
            : '提示：引擎包与模型是两回事——模型决定翻译质量，引擎包只决定推理速度。'
                  '不导入引擎包也能用内置 CPU 引擎（$kBundledLlamaEngineVersion）；'
                  'GPU 引擎包驱动异常时可在设置页勾选「强制使用 CPU 推理」。'
                  '选 CUDA 包看 nvidia-smi 右上角「CUDA Version」：13.x 且显卡为 GTX 16 / RTX 20 系及以后可选 13.5，'
                  '12.x、不确定或 GTX 10 系老卡选 12.4；N 卡用户嫌麻烦可直接用 Vulkan 包。',
        style: TextStyle(
          fontSize: 12,
          height: 1.5,
          color: scheme.onSurfaceVariant.withValues(alpha: .85),
        ),
      ),
    );
  }
}
