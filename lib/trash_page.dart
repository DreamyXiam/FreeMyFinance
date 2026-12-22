import 'package:flutter/material.dart';

import 'be_ui.dart';
import 'category_visuals.dart';
import 'ledger.dart';

class TrashPage extends StatefulWidget {
  final Ledger ledger;
  const TrashPage({super.key, required this.ledger});

  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  List<Entry> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loaded = await DeletedEntryStore.load();
    if (mounted) {
      setState(() {
        _items = loaded;
        _loading = false;
      });
    }
  }

  String _accountName(String accountId) {
    for (final a in widget.ledger.accounts) {
      if (a.id == accountId) return a.name;
    }
    return '原账户已删除';
  }

  bool _hasAccount(String accountId) =>
      widget.ledger.accounts.any((a) => a.id == accountId);

  Future<void> _restore(Entry entry) async {
    if (!_hasAccount(entry.accountId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('原账户已被删除，无法直接恢复该账单')),
      );
      return;
    }
    await widget.ledger.restoreDeletedEntry(entry);
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已恢复：${entry.note.isNotEmpty ? entry.note : entry.category}（¥${(entry.cents / 100).toStringAsFixed(2)}）',
          ),
        ),
      );
    }
  }

  Future<void> _deleteForever(Entry entry) async {
    await DeletedEntryStore.remove(entry.id);
    await _load();
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空回收站？'),
        content: const Text('清空后，已删除的账单将无法再恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await DeletedEntryStore.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('误删账单恢复'),
        actions: [
          if (_items.isNotEmpty)
            TextButton(
              onPressed: _clearAll,
              child: const Text('清空'),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.restore_from_trash_outlined,
                      size: 56,
                      color: c.muted.withValues(alpha: 0.6),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '暂无已删除账单',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '最近删除的最多 50 笔账单会自动保留在这里，方便误删时一键恢复。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.muted, fontSize: 12.5, height: 1.4),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              itemCount: _items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final entry = _items[index];
                final visual = CategoryVisuals.resolve(
                  entry.category,
                  income: entry.income,
                  isDark: c.isDark,
                );
                final dateStr =
                    '${entry.date.year}-${entry.date.month.toString().padLeft(2, '0')}-${entry.date.day.toString().padLeft(2, '0')}';
                final title = entry.note.isNotEmpty
                    ? entry.note
                    : entry.category;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: c.card,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: visual.background,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          visual.icon,
                          color: visual.foreground,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${entry.category} · ${_accountName(entry.accountId)} · $dateStr',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: c.muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${entry.income ? '+' : '-'}¥${(entry.cents / 100).toStringAsFixed(2)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                              color: entry.income ? c.success : c.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () => _restore(entry),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.accentSoft,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '恢复',
                                    style: TextStyle(
                                      color: c.accent,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              InkWell(
                                onTap: () => _deleteForever(entry),
                                borderRadius: BorderRadius.circular(12),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    Icons.delete_outline,
                                    size: 16,
                                    color: c.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
