import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_sync.dart';
import 'update_checker.dart';
import 'update_download.dart';

class UpdateSettingsPage extends StatefulWidget {
  final String? authToken;
  const UpdateSettingsPage({super.key, this.authToken});

  @override
  State<UpdateSettingsPage> createState() => _UpdateSettingsPageState();
}

class _UpdateSettingsPageState extends State<UpdateSettingsPage> {
  UpdateSource source = UpdateSource.server;
  String serverUrl = defaultCloudSyncServerUrl;
  bool checking = false;
  String? status;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) {
        final storedUrl = prefs.getString('cloud_sync_server_url_v1');
        setState(() {
          source = preferredUpdateSource(
            prefs.getString(updateSourcePreferenceKey),
          );
          if (storedUrl != null &&
              storedUrl.isNotEmpty &&
              storedUrl != 'http://8.133.211.34:4433' &&
              storedUrl != 'https://8.133.211.34:4433' &&
              !storedUrl.contains('sync.dexyumc0.bond') &&
              storedUrl != 'https://sync.sitmc.club' &&
              !storedUrl.contains('frp-six.com:42599')) {
            serverUrl = storedUrl;
          }
        });
      }
    });
  }

  Future<void> select(UpdateSource value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(updateSourcePreferenceKey, value.name);
    if (mounted) {
      setState(() {
        source = value;
        status = null;
      });
    }
  }

  Future<void> checkNow() async {
    setState(() {
      checking = true;
      status = null;
    });
    final checker = UpdateChecker();
    try {
      final update = await checker.check(
        appVersion,
        source: source,
        serverUrl: serverUrl,
        authToken: widget.authToken,
      );
      if (mounted) {
        setState(
          () => status = update == null
              ? '当前已是最新版'
              : '发现${update.isBeta ? '测试版' : '新版本'} ${update.version}',
        );
        if (update != null) {
          await showDialog<void>(
            context: context,
            builder: (_) => UpdatePrompt(update: update),
          );
        }
      }
    } catch (_) {
      if (mounted) setState(() => status = '检查失败，请确认网络或切换更新源后重试');
    } finally {
      checker.close();
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('更新设置')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          '应用启动时检查最新正式版',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        RadioGroup<UpdateSource>(
          groupValue: source,
          onChanged: (v) {
            if (v != null) select(v);
          },
          child: Column(
            children: [
              RadioListTile<UpdateSource>(
                title: const Text('官方国内直连源（推荐）'),
                subtitle: const Text('直接获取精简版本信息（无需访问 GitHub）'),
                value: UpdateSource.server,
              ),
              const RadioListTile<UpdateSource>(
                title: Text('GitHub Release'),
                subtitle: Text('从 GitHub 官方发布页检查并下载'),
                value: UpdateSource.github,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Text('国内直连源仅传输几百字节版本信息，APK 安装包通过外部高速直链（如 Cloudreve 网盘）分发，升级时请直接覆盖安装。'),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: checking ? null : checkNow,
          icon: const Icon(Icons.refresh),
          label: const Text('立即检查更新'),
        ),
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: SelectableText(status!),
          ),
        const SizedBox(height: 20),
        const Center(child: Text('FreeMyFinance  v$appVersion')),
      ],
    ),
  );
}
