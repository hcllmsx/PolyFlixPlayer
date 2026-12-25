import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/app_snack_bar.dart';
import 'update_service.dart';

/// 作者 QQ 频道社区（社区 / 用户反馈入口）。
const String kQqChannelId = 'pd95909710';
const String kQqChannelUrl = 'https://pd.qq.com/s/1llhjcm8e9';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _currentVersion = '1.0.0';
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadLocalVersion();
  }

  Future<void> _loadLocalVersion() async {
    final v = await UpdateChecker.getLocalVersion();
    if (mounted) setState(() => _currentVersion = v);
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.parse(url);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          buildSnackBar(context, content: Text('无法打开链接: $url')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          buildSnackBar(context, content: Text('打开链接失败: $e')),
        );
      }
    }
  }

  Future<void> _copyChannelId() async {
    await Clipboard.setData(const ClipboardData(text: kQqChannelId));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      buildSnackBar(context, content: const Text('已复制频道号：$kQqChannelId')),
    );
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);

    try {
      final latest = await UpdateChecker.fetchLatestRelease();
      if (!mounted) return;

      if (latest == null) {
        _showUpdateDialog(
          title: '检查更新',
          content: kUpdateCheckFailedMessage,
        );
      } else if (UpdateChecker.isNewerVersion(latest.version, _currentVersion)) {
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ForceUpdateDialog(
            remoteVersion: latest.version,
            currentVersion: _currentVersion,
            releaseNotes: latest.notes,
          ),
        );
      } else {
        _showUpdateDialog(
          title: '检查更新',
          content: '当前已是最新版本 (v$_currentVersion)。',
        );
      }
    } catch (_) {
      if (mounted) {
        _showUpdateDialog(
          title: '检查更新',
          content: kUpdateCheckFailedMessage,
        );
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  void _showUpdateDialog({
    required String title,
    required String content,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(
          Icons.system_update_rounded,
          color: Theme.of(ctx).colorScheme.primary,
        ),
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
          if (actionLabel != null && onAction != null)
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                onAction();
              },
              child: Text(actionLabel),
            ),
        ],
      ),
    );
  }

  /// 展示本软件用到的全部开源组件许可。
  ///
  /// 不需要手工维护这份清单：Flutter 在构建时会把所有依赖（含 `third_party/`
  /// 下本地 vendor 的包）的 LICENSE 汇总成 `NOTICES.Z` 打进应用包，
  /// `LicensePage` 直接读取并渲染，以后新增依赖会自动出现在里面。
  void _showLicenses() {
    showLicensePage(
      context: context,
      applicationName: '影现播放器',
      applicationVersion: 'v$_currentVersion',
      applicationIcon: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset(
          'assets/images/logo.png',
          width: 44,
          height: 44,
          fit: BoxFit.cover,
        ),
      ),
      applicationLegalese: 'PolyFlixPlayer · by 莫莫先生\n本项目基于 GPL-3.0 协议开源',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('关于影现播放器')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          // 宽屏（电脑端）走左右双栏；窄屏保留竖向单栏
          if (constraints.maxWidth >= 960) {
            return _buildDesktop(context);
          }
          return _buildCompact(context);
        },
      ),
    );
  }

  /// 宽屏双栏布局：左侧信息主卡（更新 / 许可），右侧社区与相关链接。
  Widget _buildDesktop(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            scheme.primaryContainer.withValues(alpha: isDark ? .16 : .38),
            scheme.surface.withValues(alpha: 0),
          ],
          stops: const [0, .55],
        ),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(40, 28, 40, 36),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 340,
                      child: _buildHeroCard(context, scheme, isDark),
                    ),
                    const SizedBox(width: 28),
                    Expanded(child: _buildSideColumn(context, scheme)),
                  ],
                ),
                const SizedBox(height: 28),
                Text(
                  'PolyFlixPlayer · by 莫莫先生 · 本项目基于 GPL-3.0 协议开源',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant.withValues(alpha: .7),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroCard(
    BuildContext context,
    ColorScheme scheme,
    bool isDark,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(26, 30, 26, 26),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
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
      child: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: .28),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Image.asset(
                'assets/images/logo.png',
                width: 96,
                height: 96,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            '影现播放器',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -.6,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: .75),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'v$_currentVersion',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '一个「会识别自己人」的万能播放器',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.person_outline_rounded,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
              Text(
                '莫莫先生',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 26),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton.tonalIcon(
              onPressed: _checkingUpdate ? null : _checkUpdate,
              icon: _checkingUpdate
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    )
                  : const Icon(Icons.system_update_alt_rounded, size: 18),
              label: Text(_checkingUpdate ? '正在检查最新版本…' : '检查更新'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 42,
            child: OutlinedButton.icon(
              onPressed: _showLicenses,
              icon: const Icon(Icons.description_outlined, size: 17),
              label: const Text('开源软件许可'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSideColumn(BuildContext context, ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _QqChannelCard(
          onOpenLink: () => _openUrl(kQqChannelUrl),
          onCopyChannelId: _copyChannelId,
        ),
        const SizedBox(height: 22),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 12),
          child: Text(
            '相关链接',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: .3,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _AboutLinkTile(
                  icon: Icons.language_rounded,
                  title: '软件官网',
                  subtitle: 'polyflix.sxrec.com',
                  onTap: () => _openUrl('https://polyflix.sxrec.com/'),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _AboutLinkTile(
                  icon: Icons.code_rounded,
                  title: '开源仓库',
                  subtitle: 'hcllmsx/PolyFlixPlayer',
                  onTap: () =>
                      _openUrl('https://github.com/hcllmsx/PolyFlixPlayer'),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _AboutLinkTile(
                  icon: Icons.person_outline_rounded,
                  title: '联系作者',
                  subtitle: 'Bilibili · 莫莫先生',
                  onTap: () =>
                      _openUrl('https://space.bilibili.com/255947051'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 窄屏（手机竖屏或小窗口）单栏布局。
  Widget _buildCompact(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      children: [
        Center(
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Image.asset(
                  'assets/images/logo.png',
                  width: 76,
                  height: 76,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '影现播放器',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'v$_currentVersion',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                leading: _checkingUpdate
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.system_update_alt_rounded),
                title: const Text('检查更新'),
                subtitle: Text(
                  _checkingUpdate ? '正在检查最新版本…' : '当前版本: v$_currentVersion',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _checkingUpdate ? null : _checkUpdate,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                leading: const Icon(Icons.language_rounded),
                title: const Text('软件官网'),
                subtitle: const Text('polyflix.sxrec.com'),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () => _openUrl('https://polyflix.sxrec.com/'),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                leading: const Icon(Icons.code_rounded),
                title: const Text('开源链接'),
                subtitle: const Text('点击查看 github 仓库'),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () =>
                    _openUrl('https://github.com/hcllmsx/PolyFlixPlayer'),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                leading: const Icon(Icons.person_outline_rounded),
                title: const Text('联系作者'),
                subtitle: const Text('bilibili 莫莫先生'),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () => _openUrl('https://space.bilibili.com/255947051'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _QqChannelCard(
          onOpenLink: () => _openUrl(kQqChannelUrl),
          onCopyChannelId: _copyChannelId,
        ),
        const SizedBox(height: 24),
        Center(
          child: Text(
            'PolyFlixPlayer · by 莫莫先生\n一个"会识别自己人"的万能播放器',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: scheme.onSurfaceVariant.withValues(alpha: .7),
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: _showLicenses,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                '开源软件许可',
                style: TextStyle(
                  color: scheme.onSurfaceVariant.withValues(alpha: .7),
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 桌面端相关链接磁贴。
class _AboutLinkTile extends StatelessWidget {
  const _AboutLinkTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(alpha: .65),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(
                      icon,
                      size: 21,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.north_east_rounded,
                    size: 17,
                    color: scheme.onSurfaceVariant.withValues(alpha: .65),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// QQ 频道社区卡片：二维码 + 频道号（点击复制）+ 邀请链接三件套。
class _QqChannelCard extends StatelessWidget {
  const _QqChannelCard({
    required this.onOpenLink,
    required this.onCopyChannelId,
  });

  final VoidCallback onOpenLink;
  final VoidCallback onCopyChannelId;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final qr = Container(
      width: 116,
      height: 116,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Image.asset(
        'assets/images/qqpd-mmxs.png',
        fit: BoxFit.contain,
        semanticLabel: 'QQ 频道二维码',
      ),
    );

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '莫莫先生 · QQ 频道',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Tooltip(
          message: '点击复制频道号',
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onCopyChannelId,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: .55),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    kQqChannelId,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.copy_rounded,
                    size: 14,
                    color: scheme.onPrimaryContainer,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '作者各项目的讨论分区，欢迎反馈问题、交流想法',
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Tooltip(
          message: '在浏览器或 QQ 中打开',
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onOpenLink,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      kQqChannelUrl,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.primary,
                        decoration: TextDecoration.underline,
                        decorationColor: scheme.primary.withValues(alpha: .5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.open_in_new_rounded,
                    size: 13,
                    color: scheme.primary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.forum_rounded, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                const Text(
                  'QQ 频道社区',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                // 宽屏左右排布；窄屏把二维码居中放上面，避免右侧文字被挤压
                if (constraints.maxWidth >= 440) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      qr,
                      const SizedBox(width: 16),
                      Expanded(child: info),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(child: qr),
                    const SizedBox(height: 12),
                    SizedBox(width: double.infinity, child: info),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
