import 'package:flutter/material.dart';

import 'be_ui.dart';
import 'simple_markdown.dart';
import 'update_checker.dart';

class ReleaseHistoryEntry {
  final String version;
  final String date;
  final String tag;
  final String markdown;

  const ReleaseHistoryEntry({
    required this.version,
    required this.date,
    this.tag = '',
    required this.markdown,
  });
}

const List<ReleaseHistoryEntry> releaseHistoryEntries = [
  ReleaseHistoryEntry(
    version: '1.2.0',
    date: '2026-12-25',
    tag: '当前版本',
    markdown: '''### 桌面小组件（Android & iOS）
- **新增 4 款桌面小组件**：**财务概览**、**快捷记账**、**本月预算**、**当日收支**，支持预览图与演示模式同步刷新
- **安全与隐私**：支持余额隐藏模式（`****`），银行卡 **CVV 安全码**编辑与查看均强制要求指纹/面容等生物验证（不影响应用锁设置）

### 自动记账与分类记忆规则全面升级
- **修复商户与商品关键词提取**：打通 Android 原生无障碍、翻转识图、截图 OCR 与通知解析全链路，支持识别支付宝「账单分类」
- **分类记忆规则增强**：一键确认与编辑确认均自动拆填「商户名 + 关键词」，合并保留已有自定义关键词，银行卡尾号严格匹配
- **忽略后支持重新识别**：点击忽略或清空待确认账单后同步清除指纹缓存，除非账本已真实入账否则不再误跳过

### 云同步 HTTPS 升级与测试版更新
- **升级至公网信任 HTTPS**：云同步、登录凭证、每日汇率与更新检查全程 TLS 加密，自动迁移旧 HTTP 地址
- **支持测试用户定向推送更新**：登录账号被服务端标记为测试用户后可优先接收测试版更新
- **新增内置卡面**：中国工商银行 · 工商银行马年生肖卡一马当先版''',
  ),
  ReleaseHistoryEntry(
    version: '1.1.2',
    date: '2026-12-20',
    tag: '',
    markdown: '''### 翻转手机快捷记账与自动记账增强
- **翻转手势识别（Android 11+）**：在微信 / 支付宝账单页 **`正面 → 反面 → 正面`** 翻转手机，短震动并触发无障碍截屏 + 本地离线 OCR 识别账单
- **横幅弹窗提醒**：升级自动记账通知为高优先级悬浮弹窗（`IMPORTANCE_HIGH`），支持一键「编辑详情 / 直接记账」
- **账户智能匹配与查重**：微信 `零钱` 自动匹配微信账户、`银行卡(XXXX)` 按尾号严格匹配（无对应账户留空手动选）；自动跨通道查重（秒级识别与翻转 OCR 不再重复入队）
- **备注提取增强**：支持提取左上角商户名与商品说明写入备注

### 误删账单恢复
- **新增「我的 → 数据备份与安全 → 误删账单恢复」**：自动保留最近删除的最多 50 笔账单，支持一键恢复或清空''',
  ),
  ReleaseHistoryEntry(
    version: '1.1.1',
    date: '2026-12-20',
    tag: '',
    markdown: '''- 修复已知问题''',
  ),
  ReleaseHistoryEntry(
    version: '1.1.0',
    date: '2026-12-20',
    tag: '',
    markdown: '''### 界面与导航全面重构
- **悬浮 3 栏胶囊底栏**（`概览` · `账户` · `统计`），右上角 **`⋯`** 进入独立「我的」主页
- **概览页与账单页合并**：顶部总余额卡（含剩余预算与日均可花）+ 可折叠收支月历 + 横向筛选胶囊与完整账单流
- **统计页 Bento 4 大信息块**：净结余 & 结余率胶囊、2×2 核心指标网格、预算执行进度条与多色分段分类占比条
- **多巴胺彩色分类与 4 套皮肤**：清透薄荷（`#39C5BB` 默认）/ 晴空深海 / 蜜桃珊瑚 / 星夜紫罗
- **4 款 `#39C5BB` 3D 桌面图标切换**，补齐 Android 自适应图标消除白边

### 云同步、个人头像与隐私隔离
- **双模式云同步**：支持邮箱 6 位验证码账号与 WebDAV 网盘直连，保留最近 10 个历史快照随时回滚
- **个人头像与偏好同步**：支持 12 款预设头像或相册自定义裁剪上传；自动同步记账天数、累计笔数、主题、提醒与分类规则
- **CVV 安全码仅存本机**：与完整卡号一同硬件级隔离，客户端与服务端双重剥离，绝不上传云端

### AI 模板、国内直连更新与瘦身
- **6 套内置 AI 分析提示词**：支持设置页与诊断弹窗一键切换，新增 API Key 连通性测试
- **国内直连更新源 + Markdown 更新日志**：精简 JSON 检查接口，APK 外链分发保护流量
- **安装包直降 82.1%**：Release APK 从 `93.1 MB` 精简至 **`16.64 MB`**（完整保留离线中文 OCR）
- **自建桌面 GUI 服务端**：基于 shadcn/ui Zinc 风格 `tkinter` 控制面板，纯 JSON API 无 Web 后台暴露''',
  ),
  ReleaseHistoryEntry(
    version: '1.0.4',
    date: '2026-12-11',
    tag: '正式版',
    markdown: '''### 智能记账与 AI 费用透明化
- **截图一键记账**：支持系统分享唤起，内置 **本地离线中文 OCR（ML Kit）** 与 **DeepSeek 视觉 AI** 双引擎自由切换
- **AI Token 用量与费用估算**：实时统计累计调用与 Token 消耗，按 `deepseek-flash` 空闲/高峰时段估算人民币金额
- **待确认账单优化**：采用圆角虚线卡片展示在账单页顶部，支持编辑笔修改与右滑渐变红删除

### 3D 卡包、账户与演示模式
- **真 3D 物理堆叠卡包**：支持 `3D 滚轮` / `扑克扇形` / `螺旋画廊`、跟手镭射反光、双击 180° 翻转仿真卡背与随机抽卡
- **长按拖动排序账户**：取消上移/下移按钮，改为流畅长按拖拽排序
- **零侵入演示模式**：纯内存账本隔离，完整体验全部功能而不改动任何真实数据''',
  ),
  ReleaseHistoryEntry(
    version: '1.0.3',
    date: '2026-12-08',
    tag: '正式版',
    markdown: '''- **隐私余额隐藏**：一键隐藏账户总余额与卡包余额，状态自动持久化
- **应用内 APK 更新**：支持双源检查与进度条下载，安装前严格校验包名、签名证书与版本号
- **卡面本地缓存**：已选账户卡面图片自动缓存 30 天，打开卡包更迅速''',
  ),
  ReleaseHistoryEntry(
    version: '1.0.2',
    date: '2026-12-05',
    tag: '正式版',
    markdown: '''- **账户管理体验优化**：完善多币种编辑、卡面选择流程与备用镜像下载源支持
- **Android 兼容性与隐私修复**：优化应用锁认证流程及系统兼容表现''',
  ),
  ReleaseHistoryEntry(
    version: '1.0.1',
    date: '2026-12-03',
    tag: '正式版',
    markdown: '''- **修复 Android 启动图标适配**与真机验证问题
- 完善 iOS 与 Android 双端构建流水线文档''',
  ),
  ReleaseHistoryEntry(
    version: '1.0.0',
    date: '2026-12-01',
    tag: '首个正式版',
    markdown: '''- **本地优先多币种账本**：支持 `CNY` / `HKD` / `USD` / `EUR` / `GBP` 精确整数核算
- **完整账户与账单流**：现金、储蓄卡、信用卡、投资、负债、应收账款与转账
- **月历概览、周期账单、统计报表与月度预算**
- **DeepSeek AI 账单分析**：支持自定义提示词与本地历史分析报告
- **加密备份与导出**：AES-GCM 加密备份、JSON 备份、CSV 与 `.xlsx` Excel 导出''',
  ),
];

class ChangelogPage extends StatelessWidget {
  const ChangelogPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('历代版本更新内容')),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 36),
        itemCount: releaseHistoryEntries.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final entry = releaseHistoryEntries[index];
          final isCurrent = entry.version == appVersion;
          return Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isCurrent ? c.accent.withValues(alpha: 0.55) : c.border,
                width: isCurrent ? 1.4 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'v${entry.version}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                    if (entry.tag.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: isCurrent ? c.accentSoft : c.surface,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          entry.tag,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isCurrent ? c.accent : c.muted,
                          ),
                        ),
                      ),
                    ],
                    const Spacer(),
                    Text(
                      entry.date,
                      style: TextStyle(fontSize: 12, color: c.muted),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1),
                ),
                SimpleMarkdownView(
                  data: entry.markdown,
                  baseStyle: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: c.ink,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
