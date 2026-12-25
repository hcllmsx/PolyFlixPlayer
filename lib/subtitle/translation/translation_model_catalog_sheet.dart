/// 全部翻译模型对照表（Hy-MT3 GGUF + 已导入状态）。
///
/// 与语音模型对照表一致：应用**不内置下载**，用户按表格到腾讯混元
/// ModelScope 官方仓库下载同名 `.gguf`，再用设置页的「导入模型」导入。
///
/// 按当前平台过滤：
/// - Windows（桌面）：列出 1.8B / 7B / 30B-A3B 全部推荐量化档位；
/// - 手机端（Android）：只列出适合手机运行的 1.8B 档位（7B / 30B-A3B 需要 PC 内存）。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../settings/download_source_card.dart';
import '../../utils/app_toast.dart';
import '../../utils/platform_utils.dart';
import 'llama_engine_pack.dart';
import 'translation_model_manager.dart';

/// 一个可下载的官方翻译模型文件。
class TranslationCatalogEntry {
  const TranslationCatalogEntry({
    required this.fileName,
    required this.sizeLabel,
    required this.summary,
    required this.detailHint,
    required this.group,
    this.mobile = false,
    this.recommended = false,
  });

  /// ModelScope 官方仓库里的原始文件名（须保持同名，便于直接导入）。
  final String fileName;

  final String sizeLabel;

  /// 第一行说明：模型档位核心定位。
  final String summary;

  /// 第二行弱化说明：内存/速度/适用平台建议。
  final String detailHint;

  /// 所属分组标题。
  final String group;

  /// 是否适合手机端（Android）展示与运行。
  final bool mobile;

  /// 界面加「推荐」标记。
  final bool recommended;
}

const String _g18 = 'Hy-MT3-1.8B-GGUF（轻量 · 手机与 Windows 均适合）';
const String _g7 = 'Hy-MT3-7B-GGUF（更高翻译质量 · 推荐 Windows）';
const String _g30 = 'Hy-MT3-30B-A3B-GGUF（MoE 大模型 · 需要大内存 · Windows）';

/// 翻译模型清单（对应 ModelScope `Tencent-Hunyuan/Hy-MT3-*-GGUF` 官方仓库）。
const List<TranslationCatalogEntry> translationModelCatalog = [
  TranslationCatalogEntry(
    fileName: 'Hy-MT3-1.8B-Q4_K_M.gguf',
    sizeLabel: '1.26 GB',
    summary: '混元 1.8B 翻译模型 · Q4_K_M 量化',
    detailHint: '体积最小、速度最快；手机端与低配 Windows 首选',
    group: _g18,
    mobile: true,
    recommended: true,
  ),
  TranslationCatalogEntry(
    fileName: 'Hy-MT3-1.8B-Q8_0.gguf',
    sizeLabel: '1.78 GB',
    summary: '混元 1.8B 翻译模型 · Q8_0 量化',
    detailHint: '精度更高、内存占用略增；Windows 日常推荐，高配手机也可用',
    group: _g18,
    mobile: true,
  ),
  TranslationCatalogEntry(
    fileName: 'Hy-MT3-7B-IQ2.gguf',
    sizeLabel: '3.60 GB',
    summary: '混元 7B 翻译模型 · IQ2 量化',
    detailHint: '7B 档位里体积最小，低内存电脑想试 7B 时选它',
    group: _g7,
  ),
  TranslationCatalogEntry(
    fileName: 'Hy-MT3-7B-Q4_K_M.gguf',
    sizeLabel: '4.79 GB',
    summary: '混元 7B 翻译模型 · Q4_K_M 量化',
    detailHint: '质量与速度平衡；内存 16GB 及以上的 Windows 电脑推荐',
    group: _g7,
    recommended: true,
  ),
  TranslationCatalogEntry(
    fileName: 'Hy-MT3-7B-Q8_0.gguf',
    sizeLabel: '8.13 GB',
    summary: '混元 7B 翻译模型 · Q8_0 量化',
    detailHint: '接近原模型精度，体积较大，适合 32GB 内存的电脑',
    group: _g7,
  ),
  TranslationCatalogEntry(
    fileName: 'Hy-MT3-30B-A3B-IQ2.gguf',
    sizeLabel: '12.19 GB',
    summary: '混元 30B-A3B MoE 翻译模型 · IQ2 量化',
    detailHint: '激活参数少但总体积大，需要至少 16GB 可用内存',
    group: _g30,
  ),
  TranslationCatalogEntry(
    fileName: 'Hy-MT3-30B-A3B-Q4_K_M.gguf',
    sizeLabel: '18.16 GB',
    summary: '混元 30B-A3B MoE 翻译模型 · Q4_K_M 量化',
    detailHint: '旗舰翻译质量，建议 32GB 及以上内存',
    group: _g30,
  ),
  TranslationCatalogEntry(
    fileName: 'Hy-MT3-30B-A3B-Q8_0.gguf',
    sizeLabel: '30.54 GB',
    summary: '混元 30B-A3B MoE 翻译模型 · Q8_0 量化',
    detailHint: '接近无损精度，体积很大，仅适合高配电脑',
    group: _g30,
  ),
];

/// 当前平台可见的模型清单：手机端只列 1.8B，Windows 列全部。
List<TranslationCatalogEntry> translationModelsForPlatform() {
  if (isMobilePlatform) {
    return translationModelCatalog.where((e) => e.mobile).toList();
  }
  return translationModelCatalog;
}

/// 翻译模型面板返回结果。
class TranslationModelCatalogResult {
  const TranslationModelCatalogResult({required this.fileName});

  final String fileName;
}

class TranslationModelCatalogSheet extends StatefulWidget {
  const TranslationModelCatalogSheet({super.key, this.selectedFileName});

  final String? selectedFileName;

  static Future<TranslationModelCatalogResult?> show(
    BuildContext context, {
    String? selectedFileName,
  }) {
    return showModalBottomSheet<TranslationModelCatalogResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          TranslationModelCatalogSheet(selectedFileName: selectedFileName),
    );
  }

  @override
  State<TranslationModelCatalogSheet> createState() =>
      _TranslationModelCatalogSheetState();
}

class _TranslationModelCatalogSheetState
    extends State<TranslationModelCatalogSheet> {
  Set<String> _imported = {};
  bool _loading = true;
  String? _hoveredFileName;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final models = await TranslationModelManager.instance.resolveModels();
    if (!mounted) return;
    setState(() {
      _imported = models.map((m) => m.fileName).toSet();
      _loading = false;
    });
  }

  Future<void> _delete(TranslationCatalogEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除模型'),
        content: Text(
          '确定要删除 ${entry.fileName} 吗？\n'
          '删除的是已导入到模型目录的文件，需要时可重新导入。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await TranslationModelManager.instance.deleteModel(entry.fileName);
    await _refresh();
    if (mounted) {
      AppToast.show(context, '已删除 ${entry.fileName}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entries = translationModelsForPlatform();
    final importedCount = entries
        .where((e) => _imported.contains(e.fileName))
        .length;
    final groups = <String>[];
    for (final e in entries) {
      if (!groups.contains(e.group)) groups.add(e.group);
    }
    final visibleLinks = Platform.isAndroid
        ? kHyMt3ModelSourceLinks.take(1).toList()
        : kHyMt3ModelSourceLinks;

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
                Icon(Icons.translate_rounded, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '全部翻译模型',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _loading
                            ? '正在检查已导入的模型…'
                            : '已导入 $importedCount / ${entries.length} 个模型',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                          height: 1.4,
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
                DownloadSourceCard(
                  title: '模型下载来源',
                  message:
                      '请到 ModelScope 腾讯混元官方仓库下载下表中的同名 .gguf 文件'
                      '（只需下载要用的那个；同仓库的 FP8 等非 GGUF 格式本应用用不到），'
                      '再用设置页的「导入模型」导入。',
                  links: visibleLinks,
                ),
                _guideCard(scheme),
                for (final group in groups) ...[
                  _groupHeader(scheme, group),
                  _columnHeader(scheme),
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

  Widget _guideCard(ColorScheme scheme) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: .45),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.tips_and_updates_outlined,
                size: 15,
                color: scheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                '选型建议',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (Platform.isAndroid) ...[
            _guideItem(
              scheme,
              platform: 'Android 版',
              content: '推荐 Hy-MT3-1.8B-Q4_K_M（约 1.26GB）；内存 8GB 以上可试 Q8_0。'
                  '7B / 30B 模型体积与内存占用过大，手机端不适用。',
            ),
          ] else ...[
            _guideItem(
              scheme,
              platform: 'Windows 版',
              content: '1.8B 速度最快、显存/内存占用小；7B 翻译质量更高，适合 16GB 以上内存；'
                  '30B-A3B 质量最好但需要 16GB 以上可用内存。',
            ),
            const SizedBox(height: 6),
            _guideItem(
              scheme,
              platform: '通用说明',
              content: '同档位 Q4_K_M 体积小、速度快，Q8_0 精度更高但更占内存；'
                  '导入后可在设置页随时切换或删除。',
            ),
          ],
        ],
      ),
    );
  }

  Widget _guideItem(
    ColorScheme scheme, {
    required String platform,
    required String content,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            platform,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: scheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            content,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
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
          SizedBox(
            width: 64,
            child: Text(
              '体积',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant.withValues(alpha: .8),
              ),
            ),
          ),
          SizedBox(
            width: 62,
            child: Text(
              '状态',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant.withValues(alpha: .8),
              ),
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

  Widget _row(ColorScheme scheme, TranslationCatalogEntry entry) {
    final imported = _imported.contains(entry.fileName);
    final selected = widget.selectedFileName == entry.fileName;
    final hovered = _hoveredFileName == entry.fileName || !isDesktopPlatform;

    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredFileName = entry.fileName),
      onExit: (_) => setState(() {
        if (_hoveredFileName == entry.fileName) _hoveredFileName = null;
      }),
      child: InkWell(
        onTap: imported
            ? () => Navigator.of(context).pop(
                  TranslationModelCatalogResult(fileName: entry.fileName),
                )
            : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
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
                              fontWeight: selected || entry.recommended
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selected
                                  ? scheme.primary
                                  : scheme.onSurface,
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
                              horizontal: 5,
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
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      entry.summary,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      entry.detailHint,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: scheme.onSurfaceVariant.withValues(alpha: .7),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 64,
                child: Text(
                  entry.sizeLabel,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              SizedBox(
                width: 62,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (imported) ...[
                      const Icon(
                        Icons.check_circle_rounded,
                        size: 16,
                        color: Colors.green,
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                        ),
                        tooltip: '删除已导入的模型',
                        onPressed: () => _delete(entry),
                      ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Text(
                          '未导入',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant.withValues(
                              alpha: .6,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _footerNote(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Text(
        Platform.isAndroid
            ? '提示：点击已导入的模型即可切换使用；模型与引擎是两回事，'
                'Android 端翻译引擎已随应用内置（$kBundledLlamaEngineVersion），无需导入引擎包。'
            : '提示：点击已导入的模型即可切换使用；模型与引擎是两回事，'
                'Windows 端已内置 CPU 翻译引擎，另可在「浏览全部引擎」中下载 CUDA / Vulkan 引擎包获得 GPU 加速。',
        style: TextStyle(
          fontSize: 12,
          height: 1.5,
          color: scheme.onSurfaceVariant.withValues(alpha: .85),
        ),
      ),
    );
  }
}
