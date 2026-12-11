import 'package:flutter/material.dart';

import 'be_ui.dart';
import 'update_checker.dart';

Future<String?> showBeToolsMenu(BuildContext context, {bool isDemoMode = false}) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    sheetAnimationStyle: reduced ? AnimationStyle.noAnimation : null,
    builder: (context) => _ToolsSheet(isDemoMode: isDemoMode),
  );
}

class _ToolItem {
  final String id, title, subtitle;
  final IconData icon;
  const _ToolItem(this.id, this.title, this.subtitle, this.icon);
}

const _groups = <String, List<_ToolItem>>{
  '日常管理': [
    _ToolItem(
      'auto-capture',
      '自动记账（微信/支付宝）',
      'Android 监听支付通知并一键确认入账',
      Icons.bolt_rounded,
    ),
    _ToolItem('recurring', '周期账单', '管理固定收支', Icons.repeat_rounded),
    _ToolItem('categories', '分类管理', '整理账单分类', Icons.category_outlined),
    _ToolItem('reminders', '记账提醒', '设置每日提醒', Icons.notifications_none_rounded),
    _ToolItem('rates', '汇率设置', '手动或联网获取参考汇率', Icons.currency_exchange_rounded),
    _ToolItem(
      'ai-settings',
      'AI 分析设置',
      'DeepSeek API Key 与默认提示词',
      Icons.auto_awesome_outlined,
    ),
  ],
  '数据与备份': [
    _ToolItem(
      'encrypted',
      '导出加密备份',
      '使用密码保护备份',
      Icons.enhanced_encryption_outlined,
    ),
    _ToolItem('export', '导出未加密备份', '保存完整账本数据', Icons.ios_share_rounded),
    _ToolItem('import', '恢复备份', '从备份文件恢复账本', Icons.restore_rounded),
    _ToolItem('csv', '导出账单 CSV', '用于表格处理', Icons.table_rows_outlined),
    _ToolItem('xlsx', '导出账单 Excel', '导出可筛选表格', Icons.grid_on_rounded),
  ],
  '隐私与安全': [
    _ToolItem(
      'theme',
      '外观与深色模式',
      '跟随系统、浅色或深色主题',
      Icons.dark_mode_outlined,
    ),
    _ToolItem('lock', '应用锁', '使用设备身份验证', Icons.lock_outline_rounded),
    _ToolItem('storage-security', '本地账本加密', '管理设备内数据保护', Icons.shield_outlined),
  ],
  '关于应用': [
    _ToolItem(
      'updates',
      '更新设置',
      '选择 GitHub 或仓库备用下载源',
      Icons.system_update_alt_rounded,
    ),
    _ToolItem(
      'demo-mode',
      '演示模式',
      '使用内置示例数据充分体验功能，不影响真实账本',
      Icons.play_circle_outline_rounded,
    ),
  ],
};

class _ToolsSheet extends StatelessWidget {
  final bool isDemoMode;
  const _ToolsSheet({this.isDemoMode = false});
  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .78,
      minChildSize: .45,
      maxChildSize: .94,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '工具与设置',
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '管理账本、备份与安全',
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '关闭菜单',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          for (final group in _groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 22, 4, 9),
              child: Text(
                group.key,
                style: TextStyle(
                  color: c.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: c.border),
              ),
              child: Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    for (var i = 0; i < group.value.length; i++) ...[
                      if (i > 0)
                        const Padding(
                          padding: EdgeInsets.only(left: 62, right: 14),
                          child: Divider(height: 1),
                        ),
                      _ToolRow(
                        item:
                            group.value[i].id == 'demo-mode' && isDemoMode
                            ? const _ToolItem(
                                'demo-mode',
                                '退出演示模式',
                                '当前处于演示模式，点击立即恢复真实账本',
                                Icons.exit_to_app_rounded,
                              )
                            : group.value[i],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Center(
            child: Text(
              'FreeMyFinance  v$appVersion',
              style: TextStyle(color: c.muted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolRow extends StatelessWidget {
  final _ToolItem item;
  const _ToolRow({required this.item});
  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: c.accentSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(item.icon, color: c.accent, size: 20),
      ),
      title: Text(
        item.title,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 14,
          color: c.ink,
        ),
      ),
      subtitle: Text(
        item.subtitle,
        style: TextStyle(color: c.muted, fontSize: 12),
      ),
      trailing: Icon(Icons.chevron_right_rounded, color: c.muted),
      onTap: () => Navigator.pop(context, item.id),
    );
  }
}
