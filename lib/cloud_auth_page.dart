import 'dart:async';

import 'package:flutter/material.dart';

import 'be_ui.dart';
import 'cloud_sync.dart';
import 'launcher_icon_switcher.dart';
import 'ledger.dart';
import 'theme_controller.dart';
import 'user_avatar.dart';

enum _AuthSubTab { login, register, reset }

class CloudAuthPage extends StatefulWidget {
  final CloudSyncController sync;
  final Ledger ledger;
  final bool initialRegister;

  const CloudAuthPage({
    super.key,
    required this.sync,
    required this.ledger,
    this.initialRegister = false,
  });

  @override
  State<CloudAuthPage> createState() => _CloudAuthPageState();
}

class _CloudAuthPageState extends State<CloudAuthPage> {
  bool _useWebDav = false;
  late _AuthSubTab _subTab = widget.initialRegister
      ? _AuthSubTab.register
      : _AuthSubTab.login;
  bool _busy = false;
  bool _obscurePassword = true;
  int _cooldown = 0;
  Timer? _cooldownTimer;
  CloudMeta? _meta;
  bool _loadingMeta = false;

  final _emailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _nicknameCtrl = TextEditingController();

  final _webdavUrlCtrl = TextEditingController();
  final _webdavUserCtrl = TextEditingController();
  final _webdavPassCtrl = TextEditingController();
  final _webdavEncCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.sync.webdavUrl.isNotEmpty) {
      _webdavUrlCtrl.text = widget.sync.webdavUrl;
    }
    if (widget.sync.webdavUser.isNotEmpty) {
      _webdavUserCtrl.text = widget.sync.webdavUser;
    }
    if (widget.sync.email.isNotEmpty) {
      _emailCtrl.text = widget.sync.email;
    }
    if (widget.sync.isConnected) {
      _refreshMeta();
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    _passwordCtrl.dispose();
    _nicknameCtrl.dispose();
    _webdavUrlCtrl.dispose();
    _webdavUserCtrl.dispose();
    _webdavPassCtrl.dispose();
    _webdavEncCtrl.dispose();
    super.dispose();
  }

  bool _reconnecting = false;
  bool _serverDisconnected = false;

  Future<void> _refreshMeta() async {
    if (!widget.sync.isConnected) return;
    setState(() => _loadingMeta = true);
    try {
      final m = await widget.sync.fetchMeta();
      if (mounted) {
        setState(() {
          _meta = m;
          _serverDisconnected = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _serverDisconnected = true);
        if (widget.sync.lastError == null) {
          widget.sync.setError('连接服务器失败，请点击下方重新连接');
        }
      }
    } finally {
      if (mounted) setState(() => _loadingMeta = false);
    }
  }

  Future<void> _reconnectServer() async {
    if (_reconnecting || !widget.sync.isConnected) return;
    setState(() => _reconnecting = true);
    try {
      final m = await widget.sync.reconnect();
      if (mounted) {
        setState(() {
          _meta = m;
          _serverDisconnected = false;
        });
        _toast('已重新连接服务器');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _serverDisconnected = true);
        _toast(friendlyCloudError(e));
      }
    } finally {
      if (mounted) setState(() => _reconnecting = false);
    }
  }

  void _startCooldown([int seconds = 60]) {
    _cooldownTimer?.cancel();
    setState(() => _cooldown = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_cooldown <= 1) {
        t.cancel();
        setState(() => _cooldown = 0);
      } else {
        setState(() => _cooldown -= 1);
      }
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _editServerUrlDialog() async {
    final isUsingDefault = widget.sync.serverUrl == defaultCloudSyncServerUrl;
    final ctrl = TextEditingController(
      text: isUsingDefault ? '' : widget.sync.serverUrl,
    );
    var testing = false;
    String? statusMsg;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('自定义同步节点'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '留空使用官方默认同步节点；如需连接自建服务端，可在此填写地址。',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: '自定义服务器地址（选填）',
                  hintText: '留空使用官方默认节点',
                  suffixIcon: IconButton(
                    tooltip: '恢复默认节点',
                    icon: const Icon(Icons.restore_rounded, size: 18),
                    onPressed: () => setDialogState(() {
                      ctrl.text = '';
                      statusMsg = null;
                    }),
                  ),
                ),
              ),
              if (statusMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  statusMsg!,
                  style: TextStyle(
                    fontSize: 12,
                    color: statusMsg!.startsWith('✅')
                        ? BeColors.of(ctx).success
                        : BeColors.of(ctx).danger,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: testing
                  ? null
                  : () async {
                      setDialogState(() {
                        testing = true;
                        statusMsg = '正在测试连接...';
                      });
                      try {
                        final candidate = ctrl.text.trim().isEmpty
                            ? defaultCloudSyncServerUrl
                            : ctrl.text;
                        final ok = await widget.sync.checkServerHealth(
                          candidate,
                        );
                        setDialogState(
                          () => statusMsg = ok
                              ? '✅ 服务连接正常！'
                              : '❌ 服务响应异常，请核对地址',
                        );
                      } catch (e) {
                        setDialogState(
                          () => statusMsg = '❌ ${friendlyCloudError(e)}',
                        );
                      } finally {
                        setDialogState(() => testing = false);
                      }
                    },
              child: const Text('测试连接'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  final nextUrl = ctrl.text.trim().isEmpty
                      ? defaultCloudSyncServerUrl
                      : ctrl.text;
                  await widget.sync.setServerUrl(nextUrl);
                  if (ctx.mounted) Navigator.pop(ctx);
                  _toast('已更新同步节点设置');
                } on CloudSyncException catch (e) {
                  setDialogState(() => statusMsg = '❌ ${e.message}');
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleSendCode() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _toast('请先填写正确的邮箱地址');
      return;
    }
    setState(() => _busy = true);
    try {
      final devCode = await widget.sync.sendEmailCode(
        emailAddress: email,
        purpose: _subTab == _AuthSubTab.reset ? 'reset' : 'register',
      );
      _startCooldown(60);
      if (devCode != null && devCode.isNotEmpty) {
        _codeCtrl.text = devCode;
        _toast('开发调试模式：已自动填入验证码 $devCode');
      } else {
        _toast('验证码已发送至 $email，请查收邮件');
      }
    } on CloudSyncException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast(friendlyCloudError(e, fallback: '无法连接同步服务器，请检查网络后重试'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleAfterConnected(CloudMeta meta) async {
    if (!mounted) return;
    if (widget.ledger.isDemo) {
      _toast('登录成功（当前处于演示模式，退出演示后将同步真实账本）');
      await _refreshMeta();
      return;
    }
    final localEmpty =
        widget.ledger.accounts.isEmpty && widget.ledger.entries.isEmpty;
    if (meta.hasData) {
      final daysHint = meta.bookkeepingDays > 0
          ? '、记账 ${meta.bookkeepingDays} 天'
          : '';
      final summary = meta.latestRevision > 0
          ? '检测到云端已有第 #${meta.latestRevision} 版备份（${meta.accountCount} 个账户、${meta.entryCount} 笔账单$daysHint，含头像与应用偏好设置）。'
          : '检测到云端已有保存的账本与应用设置备份。';
      final action = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('发现云端账本'),
          content: Text(
            localEmpty
                ? '$summary\n\n当前本地账本为空，是否立即将云端账本恢复到本机？'
                : '$summary\n\n请选择要保留的数据方向：',
          ),
          actions: [
            if (!localEmpty) ...[
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'push'),
                child: const Text('用本机覆盖云端'),
              ),
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'merge'),
                child: const Text('智能合并双端'),
              ),
            ],
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'pull'),
              child: const Text('从云端恢复到本机'),
            ),
          ],
        ),
      );
      if (action == 'pull') {
        await widget.sync.pullAndRestore(widget.ledger);
        _toast('已从云端完整恢复账本数据！');
      } else if (action == 'merge') {
        widget.sync.needsInitialResolution = false;
        await widget.sync.syncNow(widget.ledger);
        _toast('已自动合并本地与云端账本并同步完成！');
      } else if (action == 'push') {
        await widget.sync.pushLedger(widget.ledger, forceOverwrite: true);
        _toast('已将当前本地账本上传覆盖云端');
      }
    } else if (!localEmpty) {
      await widget.sync.pushLedger(widget.ledger, forceOverwrite: true);
      _toast('登录成功，已自动将本地账本备份至云端！');
    } else {
      _toast('账号连接成功！之后记账将自动同步到云端');
    }
    await _refreshMeta();
  }

  Future<void> _submitEmailAuth() async {
    final email = _emailCtrl.text.trim();
    final pw = _passwordCtrl.text;
    if (email.isEmpty || !email.contains('@')) {
      _toast('请输入有效的邮箱地址');
      return;
    }
    if (pw.length < 8) {
      _toast('密码长度至少需要 8 位');
      return;
    }
    if (_subTab != _AuthSubTab.login && _codeCtrl.text.trim().length != 6) {
      _toast('请输入 6 位邮箱验证码');
      return;
    }

    setState(() => _busy = true);
    try {
      CloudMeta meta;
      if (_subTab == _AuthSubTab.login) {
        meta = await widget.sync.loginWithEmail(
          emailAddress: email,
          password: pw,
        );
      } else if (_subTab == _AuthSubTab.register) {
        meta = await widget.sync.registerWithEmail(
          emailAddress: email,
          code: _codeCtrl.text,
          password: pw,
          nicknameInput: _nicknameCtrl.text,
        );
      } else {
        meta = await widget.sync.resetPasswordWithEmail(
          emailAddress: email,
          code: _codeCtrl.text,
          newPassword: pw,
        );
      }
      _passwordCtrl.clear();
      _codeCtrl.clear();
      await _handleAfterConnected(meta);
    } on CloudSyncException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast(friendlyCloudError(e, fallback: '无法连接同步服务器，请检查网络后重试'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitWebDav() async {
    setState(() => _busy = true);
    try {
      final meta = await widget.sync.connectWebDav(
        url: _webdavUrlCtrl.text,
        username: _webdavUserCtrl.text,
        password: _webdavPassCtrl.text,
        encryptionPassword: _webdavEncCtrl.text,
      );
      _webdavPassCtrl.clear();
      await _handleAfterConnected(meta);
    } on CloudSyncException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('连接 WebDAV 失败，请核对地址与网络');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _fmtTime(DateTime? dt) {
    if (dt == null) return '尚未同步';
    final l = dt.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} '
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.sync,
      builder: (context, _) {
        final c = BeColors.of(context);
        return Scaffold(
          appBar: AppBar(
            title: Text(
              widget.sync.isConnected
                  ? '云同步与账号'
                  : (widget.initialRegister ? '登录 / 注册' : '登录 / 注册云同步'),
            ),
            actions: [
              if (widget.initialRegister && !widget.sync.isConnected)
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('先离线使用'),
                ),
              if (!_useWebDav)
                IconButton(
                  tooltip: '同步服务器地址设置',
                  onPressed: _editServerUrlDialog,
                  icon: const Icon(Icons.dns_outlined),
                ),
            ],
          ),
          body: widget.sync.isConnected
              ? _buildConnectedView(c)
              : _buildAuthFormView(c),
        );
      },
    );
  }

  Widget _buildAuthFormView(BeColors c) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment<bool>(
              value: false,
              icon: Icon(Icons.mark_email_read_outlined, size: 18),
              label: Text('邮箱云账号'),
            ),
            ButtonSegment<bool>(
              value: true,
              icon: Icon(Icons.cloud_outlined, size: 18),
              label: Text('WebDAV 网盘'),
            ),
          ],
          selected: {_useWebDav},
          onSelectionChanged: (s) => setState(() => _useWebDav = s.first),
        ),
        const SizedBox(height: 16),
        if (!_useWebDav) _buildEmailAuthCard(c) else _buildWebDavCard(c),
      ],
    );
  }

  Widget _buildEmailAuthCard(BeColors c) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final item in const [
                (_AuthSubTab.login, '登录'),
                (_AuthSubTab.register, '注册'),
                (_AuthSubTab.reset, '找回密码'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ChoiceChip(
                      label: SizedBox(
                        width: double.infinity,
                        child: Text(item.$2, textAlign: TextAlign.center),
                      ),
                      selected: _subTab == item.$1,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _subTab = item.$1),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: '邮箱地址',
              prefixIcon: Icon(Icons.alternate_email_rounded),
            ),
          ),
          if (_subTab != _AuthSubTab.login) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _codeCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: const InputDecoration(
                      labelText: '6 位验证码',
                      counterText: '',
                      prefixIcon: Icon(Icons.pin_outlined),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.tonal(
                  onPressed: _busy || _cooldown > 0 ? null : _handleSendCode,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(_cooldown > 0 ? '${_cooldown}s 后重发' : '获取验证码'),
                ),
              ],
            ),
          ],
          if (_subTab == _AuthSubTab.register) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _nicknameCtrl,
              decoration: const InputDecoration(
                labelText: '昵称（选填，例如：小明）',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _passwordCtrl,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: _subTab == _AuthSubTab.reset
                  ? '设置新密码（至少 8 位）'
                  : '登录密码（至少 8 位）',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _submitEmailAuth,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                _busy
                    ? '正在处理...'
                    : switch (_subTab) {
                        _AuthSubTab.login => '登录并同步账本',
                        _AuthSubTab.register => '验证并完成注册',
                        _AuthSubTab.reset => '重置密码并登录',
                      },
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '登录后换机、重装或升级应用只需重新登录即可一键找回全部账本与分类记忆规则；断网时仍可正常离线记账。',
            style: TextStyle(fontSize: 12, color: c.muted, height: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _buildWebDavCard(BeColors c) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _webdavUrlCtrl,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'WebDAV 目录地址',
              hintText: 'https://dav.example.com/dav',
              prefixIcon: Icon(Icons.link_rounded),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _webdavUserCtrl,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'WebDAV 账号 / 用户名',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _webdavPassCtrl,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'WebDAV 应用密码',
              prefixIcon: const Icon(Icons.key_outlined),
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _webdavEncCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: '端到端加密密码（选填，推荐设置）',
              prefixIcon: Icon(Icons.enhanced_encryption_outlined),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _submitWebDav,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(_busy ? '正在连接验证...' : '连接 WebDAV 并同步'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _changeAvatar() async {
    final iconIdx = ThemeScope.maybeOf(context)?.launcherIconIndex ?? 1;
    final chosen = await showUserAvatarPickerSheet(
      context,
      currentAvatar: widget.sync.avatar,
      launcherIconIndex: iconIdx,
    );
    if (chosen == null || !mounted) return;
    try {
      await widget.sync.updateAvatar(chosen);
      _toast('个人头像已更新并同步至云端');
    } on CloudSyncException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast(friendlyCloudError(e, fallback: '更新头像失败，请检查网络后重试'));
    }
  }

  Widget _buildConnectedView(BeColors c) {
    final snapshots = _meta?.snapshots ?? const [];
    final iconIdx = ThemeScope.maybeOf(context)?.launcherIconIndex ?? 1;
    final fallbackAsset =
        LauncherIconSwitcher.optionFor(iconIdx).assetPath;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 36),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  UserAvatarView(
                    avatarValue: widget.sync.avatar,
                    fallbackAssetPath: fallbackAsset,
                    size: 52,
                    borderRadius: 16,
                    showEditBadge: true,
                    onTap: _changeAvatar,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.sync.displayIdentity,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.sync.mode == CloudSyncMode.account
                              ? widget.sync.email
                              : widget.sync.webdavUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '更换头像',
                    onPressed: _changeAvatar,
                    icon: const Icon(Icons.face_retouching_natural_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: '修改昵称',
                    onPressed: () async {
                      final ctrl = TextEditingController(
                        text: widget.sync.nickname,
                      );
                      final next = await showDialog<String>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('修改昵称'),
                          content: TextField(
                            controller: ctrl,
                            maxLength: 32,
                            decoration: const InputDecoration(
                              labelText: '新昵称',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, ctrl.text),
                              child: const Text('保存'),
                            ),
                          ],
                        ),
                      );
                      if (next != null && next.trim().isNotEmpty) {
                        try {
                          await widget.sync.updateNickname(next);
                          _toast('昵称已更新');
                        } on CloudSyncException catch (e) {
                          _toast(e.message);
                        }
                      }
                    },
                    icon: const Icon(Icons.edit_outlined, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(
                      widget.sync.lastError != null
                          ? Icons.error_outline_rounded
                          : Icons.cloud_done_rounded,
                      size: 18,
                      color: widget.sync.lastError != null
                          ? c.danger
                          : c.success,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.sync.syncing
                            ? '正在与云端同步...'
                            : (widget.sync.lastError ??
                                  '上次同步：${_fmtTime(widget.sync.lastSyncedAt)}'
                                      '${widget.sync.lastRevision > 0 ? ' · 版本 #${widget.sync.lastRevision}' : ''}'),
                        style: TextStyle(fontSize: 12.5, color: c.ink),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (_serverDisconnected || widget.sync.lastError != null)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _reconnecting || widget.sync.syncing
                        ? null
                        : _reconnectServer,
                    icon: _reconnecting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(_reconnecting ? '正在重新连接...' : '重新连接服务器'),
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: widget.sync.syncing
                            ? null
                            : () async {
                                try {
                                  final outcome = await widget.sync.syncNow(
                                    widget.ledger,
                                  );
                                  final msg = switch (outcome) {
                                    CloudSyncOutcome.pulled =>
                                      '已拉取其他设备的最新账本',
                                    CloudSyncOutcome.pushed =>
                                      '已上传最新账本到云端',
                                    CloudSyncOutcome.merged =>
                                      '已自动合并多设备修改并同步到云端',
                                    CloudSyncOutcome.upToDate =>
                                      '多设备账本已是最新，无需同步',
                                    CloudSyncOutcome.skipped =>
                                      '当前暂无需同步',
                                  };
                                  _toast(msg);
                                  await _refreshMeta();
                                } catch (e) {
                                  if (mounted) {
                                    setState(() => _serverDisconnected = true);
                                  }
                                  _toast(friendlyCloudError(e));
                                }
                              },
                        icon: const Icon(Icons.sync_rounded, size: 18),
                        label: const Text('双向同步'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: widget.sync.syncing
                            ? null
                            : () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('从云端拉取覆盖本地？'),
                                    content: const Text('将用云端最新账本替换当前设备上的账本数据。'),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('取消'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text('确认恢复'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  try {
                                    await widget.sync.pullAndRestore(
                                      widget.ledger,
                                    );
                                    _toast('已恢复云端最新账本');
                                    await _refreshMeta();
                                  } catch (e) {
                                    if (mounted) {
                                      setState(() => _serverDisconnected = true);
                                    }
                                    _toast(friendlyCloudError(e));
                                  }
                                }
                              },
                        icon: const Icon(Icons.cloud_download_outlined, size: 18),
                        label: const Text('云端恢复'),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  '多设备自动双向同步',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                subtitle: const Text('变更 3 秒后自动上传，启动或切回前台自动拉取合并其他设备改动'),
                value: widget.sync.autoSync,
                onChanged: widget.sync.setAutoSync,
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: c.accentSoft.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.shield_outlined, size: 16, color: c.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '同步范围：账本、账户图标、个人头像、记账天数、累计笔数及主题/提醒等应用设置均加密同步；完整卡号、CVV 安全码与 API Key 仅留存本机，绝不上传。',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.45,
                          color: c.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (widget.sync.mode == CloudSyncMode.account) ...[
          const SizedBox(height: 22),
          Row(
            children: [
              Text(
                '云端历史快照（最近 10 版）',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: c.ink,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: '刷新快照列表',
                onPressed: _loadingMeta ? null : _refreshMeta,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          if (_loadingMeta)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (snapshots.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: c.border),
              ),
              child: Text(
                '云端暂无历史快照，点击上方“立即上传”创建第一份备份。',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            )
          else
            ...snapshots.map(
              (s) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: c.border),
                ),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: c.accentSoft,
                    child: Text(
                      '#${s.revision}',
                      style: TextStyle(
                        color: c.accent,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  title: Text(
                    '${s.accountCount} 个账户 · ${s.entryCount} 笔账单'
                    '${s.bookkeepingDays > 0 ? ' · 记账 ${s.bookkeepingDays} 天' : ''}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  subtitle: Text(
                    '${_fmtTime(s.updatedAt)}'
                    '${s.deviceName.isEmpty ? '' : ' · ${s.deviceName}'}',
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text('回滚到版本 #${s.revision}？'),
                          content: Text(
                            '将把本机账本恢复至 ${_fmtTime(s.updatedAt)} 的历史快照。',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('恢复此版'),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) {
                        try {
                          await widget.sync.pullAndRestore(
                            widget.ledger,
                            revision: s.revision,
                          );
                          _toast('已回滚至历史版本 #${s.revision}');
                        } catch (e) {
                          _toast(friendlyCloudError(e));
                        }
                      }
                    },
                    child: const Text('回滚'),
                  ),
                ),
              ),
            ),
        ],
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () async {
            await widget.sync.logout();
            _toast('已退出云同步账号（本地账本数据完整保留）');
          },
          style: OutlinedButton.styleFrom(
            foregroundColor: c.danger,
            side: BorderSide(color: c.danger.withValues(alpha: 0.5)),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          icon: const Icon(Icons.logout_rounded, size: 18),
          label: const Text('退出当前云账号'),
        ),
      ],
    );
  }
}
