import 'package:flutter/material.dart';

import 'be_ui.dart';
import 'changelog_page.dart';
import 'cloud_auth_page.dart';
import 'cloud_sync.dart';
import 'launcher_icon_switcher.dart';
import 'ledger.dart';
import 'theme_controller.dart';
import 'trash_page.dart';
import 'update_checker.dart';
import 'user_avatar.dart';

class MyPageScreen extends StatelessWidget {
  final Ledger ledger;
  final CloudSyncController sync;
  final bool isDemoMode;
  final ValueChanged<String> onAction;

  const MyPageScreen({
    super.key,
    required this.ledger,
    required this.sync,
    required this.isDemoMode,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: MyPage(
        ledger: ledger,
        sync: sync,
        isDemoMode: isDemoMode,
        onAction: (actionId) {
          if (const {
            'demo-mode',
            'export',
            'encrypted',
            'import',
            'csv',
            'xlsx',
          }.contains(actionId)) {
            Navigator.of(context).pop(actionId);
          } else {
            onAction(actionId);
          }
        },
      ),
    );
  }
}

class MyPage extends StatelessWidget {
  final Ledger ledger;
  final CloudSyncController sync;
  final bool isDemoMode;
  final ValueChanged<String> onAction;

  const MyPage({
    super.key,
    required this.ledger,
    required this.sync,
    required this.isDemoMode,
    required this.onAction,
  });

  int _distinctDays() => sync.effectiveBookkeepingDays(ledger);

  Future<void> _pickAvatar(BuildContext context, int iconIndex) async {
    final chosen = await showUserAvatarPickerSheet(
      context,
      currentAvatar: sync.avatar,
      launcherIconIndex: iconIndex,
    );
    if (chosen == null || !context.mounted) return;
    try {
      await sync.updateAvatar(chosen);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              sync.isConnected ? '个人头像已更新并同步至云端' : '个人头像已更新（登录云同步后将自动跨设备同步）',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  String _syncSubtitle() {
    if (sync.syncing) return '正在与云端同步...';
    if (sync.lastError != null) return sync.lastError!;
    final dt = sync.lastSyncedAt;
    if (dt == null) return '已登录 · 点击管理云端备份';
    final l = dt.toLocal();
    final hm =
        '${l.month.toString().padLeft(2, '0')}/${l.day.toString().padLeft(2, '0')} '
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    return '上次同步 $hm${sync.lastRevision > 0 ? ' · #${sync.lastRevision}' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    final themeCtrl = ThemeScope.maybeOf(context);
    final iconOpt = LauncherIconSwitcher.optionFor(
      themeCtrl?.launcherIconIndex ?? 1,
    );
    final skinTitle = (themeCtrl?.skin ?? BeSkin.mint).title.replaceAll(
      '（默认）',
      '',
    );
    final iconShort = iconOpt.title.replaceAll('（默认）', '');

    return AnimatedBuilder(
      animation: sync,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
        children: [
          _buildProfileCard(context, c, iconOpt),
          const SizedBox(height: 22),
          _sectionHeader(c, '智能与日常管理'),
          _groupCard(c, [
            _MyMenuItem(
              id: 'auto-capture',
              icon: Icons.bolt_rounded,
              iconBg: const Color(0xFFE2F8F6),
              iconFg: const Color(0xFF139A90),
              title: '自动记账与截图识别',
              subtitle: '微信 / 支付宝捕获、本地 OCR 与 AI 识图',
            ),
            _MyMenuItem(
              id: 'recurring',
              icon: Icons.repeat_rounded,
              iconBg: const Color(0xFFE0F2FE),
              iconFg: const Color(0xFF0284C7),
              title: '周期账单',
              subtitle: '管理每月固定工资、房租与订阅',
            ),
            _MyMenuItem(
              id: 'categories',
              icon: Icons.category_outlined,
              iconBg: const Color(0xFFFEF3C7),
              iconFg: const Color(0xFFD97706),
              title: '分类管理',
              subtitle: '新增、重命名与合并收支分类标签',
            ),
            _MyMenuItem(
              id: 'reminders',
              icon: Icons.notifications_none_rounded,
              iconBg: const Color(0xFFFFECE8),
              iconFg: const Color(0xFFE0533C),
              title: '记账提醒',
              subtitle: '设置每日定时记账通知',
            ),
            _MyMenuItem(
              id: 'rates',
              icon: Icons.currency_exchange_rounded,
              iconBg: const Color(0xFFD1FAE5),
              iconFg: const Color(0xFF059669),
              title: '汇率设置',
              subtitle: '手动或联网更新多币种参考汇率',
            ),
            _MyMenuItem(
              id: 'ai-settings',
              icon: Icons.auto_awesome_outlined,
              iconBg: const Color(0xFFEDE9FE),
              iconFg: const Color(0xFF7C3AED),
              title: 'AI 分析设置',
              subtitle: 'DeepSeek Key、提示词与 Token 费用估算',
            ),
          ]),
          const SizedBox(height: 20),
          _sectionHeader(c, '个性化外观'),
          _groupCard(c, [
            _MyMenuItem(
              id: 'theme',
              icon: Icons.palette_outlined,
              iconBg: const Color(0xFFFCE7F3),
              iconFg: const Color(0xFFDB2777),
              title: '外观、主题与桌面图标',
              subtitle: '$skinTitle · 图标：$iconShort',
            ),
          ]),
          const SizedBox(height: 20),
          _sectionHeader(c, '数据备份与安全'),
          _groupCard(c, [
            _MyMenuItem(
              id: 'lock',
              icon: Icons.lock_outline_rounded,
              iconBg: const Color(0xFFE0E7FF),
              iconFg: const Color(0xFF4F46E5),
              title: '应用锁',
              subtitle: '使用指纹、面容或锁屏凭据保护隐私',
            ),
            _MyMenuItem(
              id: 'encrypted',
              icon: Icons.enhanced_encryption_outlined,
              iconBg: const Color(0xFFE2F8F6),
              iconFg: const Color(0xFF139A90),
              title: '导出加密备份',
              subtitle: '使用密码加密保存完整本地备份文件',
            ),
            _MyMenuItem(
              id: 'export',
              icon: Icons.ios_share_rounded,
              iconBg: const Color(0xFFE0F2FE),
              iconFg: const Color(0xFF0284C7),
              title: '导出未加密备份',
              subtitle: '导出通用 JSON 完整账本文件',
            ),
            _MyMenuItem(
              id: 'trash',
              icon: Icons.restore_from_trash_outlined,
              iconBg: const Color(0xFFFFECE8),
              iconFg: const Color(0xFFE0533C),
              title: '误删账单恢复',
              subtitle: '查看并一键恢复最近删除的账单（保留 50 笔）',
            ),
            _MyMenuItem(
              id: 'import',
              icon: Icons.restore_rounded,
              iconBg: const Color(0xFFFEF3C7),
              iconFg: const Color(0xFFD97706),
              title: '恢复备份',
              subtitle: '从本地备份文件恢复账户与账单',
            ),
            _MyMenuItem(
              id: 'csv',
              icon: Icons.table_rows_outlined,
              iconBg: const Color(0xFFD1FAE5),
              iconFg: const Color(0xFF059669),
              title: '导出账单 CSV',
              subtitle: '导出通用逗号分隔表格',
            ),
            _MyMenuItem(
              id: 'xlsx',
              icon: Icons.grid_on_rounded,
              iconBg: const Color(0xFFD1FAE5),
              iconFg: const Color(0xFF059669),
              title: '导出账单 Excel',
              subtitle: '导出带自动筛选器的 .xlsx 表格',
            ),
            _MyMenuItem(
              id: 'storage-security',
              icon: Icons.shield_outlined,
              iconBg: const Color(0xFFEDE9FE),
              iconFg: const Color(0xFF7C3AED),
              title: '本地账本加密',
              subtitle: '使用设备安全密钥加密本机账本存储',
            ),
          ]),
          const SizedBox(height: 20),
          _sectionHeader(c, '关于应用'),
          _groupCard(c, [
            _MyMenuItem(
              id: 'updates',
              icon: Icons.system_update_alt_rounded,
              iconBg: const Color(0xFFE0F2FE),
              iconFg: const Color(0xFF0284C7),
              title: '更新设置',
              subtitle: '选择官方国内直连源或 GitHub 检查更新',
            ),
            _MyMenuItem(
              id: 'changelog',
              icon: Icons.history_rounded,
              iconBg: const Color(0xFFE2F8F6),
              iconFg: const Color(0xFF139A90),
              title: '历代版本更新内容',
              subtitle: '查看 v1.0.0 至 v$appVersion 的完整更新日志',
            ),
            _MyMenuItem(
              id: 'demo-mode',
              icon: isDemoMode
                  ? Icons.exit_to_app_rounded
                  : Icons.play_circle_outline_rounded,
              iconBg: const Color(0xFFFFECE8),
              iconFg: const Color(0xFFE0533C),
              title: isDemoMode ? '退出演示模式' : '演示模式',
              subtitle: isDemoMode
                  ? '当前处于演示模式，点击立即恢复真实账本'
                  : '使用内置示例数据体验全部功能，不影响真实账本',
            ),
          ]),
          const SizedBox(height: 22),
          Center(
            child: Text(
              'FreeMyFinance  v$appVersion',
              style: TextStyle(
                color: c.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileCard(
    BuildContext context,
    BeColors c,
    LauncherIconOption iconOpt,
  ) {
    final connected = sync.isConnected;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: c.border),
        boxShadow: [
          BoxShadow(
            color: c.shadow,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -32,
            top: -36,
            child: IgnorePointer(
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      c.accent.withValues(alpha: c.isDark ? 0.22 : 0.16),
                      c.accent.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey('my-cloud-account-card'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CloudAuthPage(sync: sync, ledger: ledger),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Row(
                      children: [
                        UserAvatarView(
                          avatarValue: sync.avatar,
                          fallbackAssetPath: iconOpt.assetPath,
                          size: 54,
                          borderRadius: 16,
                          showEditBadge: true,
                          onTap: () => _pickAvatar(context, iconOpt.index),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      connected
                                          ? sync.displayIdentity
                                          : '登录 / 注册云同步',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: c.ink,
                                      ),
                                    ),
                                  ),
                                  if (connected) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.successSoft,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '已开启云同步',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: c.success,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                connected
                                    ? _syncSubtitle()
                                    : '支持邮箱验证码注册与 WebDAV · 升级换机不丢账',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: c.muted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (connected && !isDemoMode)
                          IconButton.filledTonal(
                            tooltip: '立即双向同步',
                            onPressed: sync.syncing
                                ? null
                                : () async {
                                    try {
                                      final outcome = await sync.syncNow(
                                        ledger,
                                      );
                                      if (context.mounted) {
                                        final msg = switch (outcome) {
                                          CloudSyncOutcome.pulled =>
                                            '已拉取其他设备的最新账本',
                                          CloudSyncOutcome.pushed =>
                                            '已上传最新账本至云端',
                                          CloudSyncOutcome.merged =>
                                            '已自动合并多设备改动并同步至云端',
                                          CloudSyncOutcome.upToDate =>
                                            '多设备账本已是最新，无需同步',
                                          CloudSyncOutcome.skipped =>
                                            '当前暂无需同步',
                                        };
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(content: Text(msg)),
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(friendlyCloudError(e)),
                                          ),
                                        );
                                      }
                                    }
                                  },
                            icon: sync.syncing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded, size: 19),
                          )
                        else
                          Icon(Icons.chevron_right_rounded, color: c.muted),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const Divider(height: 1),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        _statCell(c, '${_distinctDays()}', '记账天数'),
                        _statCell(c, '${ledger.entries.length}', '累计笔数'),
                        _statCell(c, '${ledger.accounts.length}', '资产账户'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statCell(BeColors c, String value, String label) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: c.ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 11.5, color: c.muted)),
      ],
    ),
  );

  Widget _sectionHeader(BeColors c, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(
      title,
      style: TextStyle(
        color: c.muted,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _groupCard(BeColors c, List<_MyMenuItem> items) => Builder(
    builder: (context) => Container(
    decoration: BoxDecoration(
      color: c.card,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: c.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Material(
      color: Colors.transparent,
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.only(left: 64, right: 16),
                child: Divider(height: 1),
              ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 3,
              ),
              leading: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: c.isDark
                      ? items[i].iconFg.withValues(alpha: 0.18)
                      : items[i].iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(items[i].icon, color: items[i].iconFg, size: 20),
              ),
              title: Text(
                items[i].title,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  color: c.ink,
                ),
              ),
              subtitle: Text(
                items[i].subtitle,
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
              trailing: Icon(Icons.chevron_right_rounded, color: c.muted),
              onTap: () {
                if (items[i].id == 'changelog') {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ChangelogPage(),
                    ),
                  );
                } else if (items[i].id == 'trash') {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TrashPage(ledger: ledger),
                    ),
                  );
                } else {
                  onAction(items[i].id);
                }
              },
            ),
          ],
        ],
      ),
    ),
  ),
  );
}

class _MyMenuItem {
  final String id;
  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final String title;
  final String subtitle;

  const _MyMenuItem({
    required this.id,
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.title,
    required this.subtitle,
  });
}
