# FreeMyFinance

**FreeMyFinance** 是一款面向 Android 与 iOS 的**本地优先（Local-First）**个人记账与多币种资产管理应用。默认纯本机离线使用，同时支持**可选自建云同步**（邮箱验证码账号 / WebDAV 网盘），让你在换机、重装与多设备之间无缝衔接，所有敏感凭据（完整卡号、CVV 安全码、API Key）始终隔离在本机安全区。

- **当前版本**：`v1.2.1`（`versionCode 12`，Android 真机 `arm64-v8a` 精简安装包约 **`16.75 MB`**）
- **下载渠道**：[GitHub Releases 最新版](https://github.com/DreamyXiam/FreeMyFinance/releases/latest) ｜ 国内备用直链见 [update_sources.md](update_sources.md)
- **默认云同步节点**：`https://8.133.211.34:4434`（兼容旧版 `HTTP :4433`）

---

## 📱 实机演示预览

以下截图均在 Android 真机 **`v1.2.0` 演示模式**下拍摄（内置示例数据，非真实账本）：

| 概览与收支月历 | 多币种账户 | Bento 统计 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/overview.png" width="240" alt="概览与收支月历" /> | <img src="docs/screenshots/accounts.png" width="240" alt="多币种账户" /> | <img src="docs/screenshots/stats.png" width="240" alt="Bento 统计" /> |

| 分类占比与 AI 诊断 | Wallet 叠层卡包 | 3D 卡背详情 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/stats_categories.png" width="240" alt="分类占比与 AI 诊断" /> | <img src="docs/screenshots/wallet.png" width="240" alt="Wallet 叠层卡包" /> | <img src="docs/screenshots/wallet_back.png" width="240" alt="3D 卡背详情" /> |

---

## 🆕 v1.2.1 更新亮点

- **连接稳定性热修复**：服务端 HTTP/HTTPS `uvicorn` `timeout_keep_alive` 由默认 `5s` 提升至 `65s`；客户端云同步与更新检查遇到旧连接断开、TLS 握手异常或超时时，自动销毁旧连接并新建 `http.Client` 重试一次，显著降低首次连不上、重试才连上的概率。

---

## 🆕 v1.2.0 更新亮点

- **多端双向同步与并发保护**：新增三方合并同步（`base_revision` + `409` 冲突自动合并重试）、递归规范化 JSON 比较、冲突合并时优先保留本地设置与分类规则、退出/换号统一清理同步状态、WebDAV 同步消除重复全量下载；服务端写入前启用 `BEGIN IMMEDIATE` 避免双端并发报错。
- **HTTPS 双栈与服务端增强**：内置 Let's Encrypt 纯 IP `shortlived` SSL 自动续期（`server/ssl_manager.py`），同时兼容旧版 `v1.1.1`（`HTTP :4433`）；后台用户表新增 **App 版本**与 **登录 IP（地域）**展示，并支持**测试用户定向推送更新**。
- **卡面库上云与批量导入**：`card_catalog.json` 从 App 内置包体迁移至服务端 `/api/v1/cards`（客户端本地缓存），新增工商银行马年生肖卡（一马当先版）、农业银行山水贵宾卡（普卡）等，服务端 GUI 新增「卡面库」标签页支持 JSON/CSV 批量导入。
- **极简卡面与 Wallet 叠层**：默认采用克制的 **「Wallet 叠层」** 风格（含随卡面主色变化的柔和氛围光）与真实物理弹簧惯性滚动；正面仅保留余额与后四位卡号，背面整合账户名、类型/币种、有效期、额度、账单日与还款日。
- **Android 4 款桌面小组件**：新增财务概览、快捷记账、本月预算（含进度条）、当日收支，支持余额隐藏打码与演示模式数据联动。
- **自动记账、分类规则与周期账单修复**：大幅优化微信/支付宝 OCR 商户提取、分类记忆规则 `exp:`/`inc:` 隔离与自动拆分预填、严格查重开关、演示模式自动记账隔离；修复周期账单 DST 偏移、季付/年付日期推进并支持编辑规则。
- **汇率与安全修复**：服务器每日汇率持久化固化至 SQLite 并每 6 小时自动刷新，修复客户端保存与恢复 `server` 来源汇率失败的问题；查看/编辑 CVV 及查看完整卡号强制使用纯生物验证（`biometricOnly: true`），无需强制开启整机应用锁。
- **iOS 证书签名兼容与快捷指令**：CI 默认生成不含 `PlugIns` 扩展与 `App Group` 的纯净无签名 IPA（保留备用桌面图标），直接兼容个人/自购证书签名；快捷指令完整支持 `freemyfinance://share-image?source=pasteboard`、`scan`、`add`、`home`。

---

## ✨ 功能特性

### 🎨 全新 Bento 界面、悬浮 3 栏导航与 `#39C5BB` 图标切换
- **简洁 3 栏悬浮胶囊底栏**：精简为 `概览` · `账户` · `统计` 三大核心页面，顶部右上角 **`⋯` 按钮**进入独立的 **「我的」主页**（名片卡展示头像、云同步状态、记账天数、累计笔数与资产账户数）。
- **概览页与账单页合二为一**：顶部总余额卡（含「本月剩余预算 & 接下来日均可花额度」）+ 可折叠收支月历（点击日期就地筛选当日账单，再次点击取消筛选），下方无缝衔接横向筛选胶囊、虚线待确认账单与完整账单流。
- **统计页 Bento 4 大信息块**：净结余 & 结余率状态胶囊 + 2×2 核心指标（期间收入 / 期间支出 / 日均支出 / 头号开支）、月度预算执行进度卡、顶部多色分段比例条 + 支出分类占比卡、AI 智能诊断卡。
- **多巴胺彩色分类与 4 套主题皮肤**：内置 30+ 分类专属彩色图标；提供 `清透薄荷（#39C5BB 默认）`、`晴空深海`、`蜜桃珊瑚`、`星夜紫罗` 4 套皮肤，完整适配浅色与深色模式（含 Android 夜间启动屏）。
- **4 款 `#39C5BB` 3D 桌面图标应用内自由切换**：补齐 Android 8.0+ Adaptive Icon 消除桌面白边，可在「我的 → 外观、主题与桌面图标」中一键切换斜角磨砂卡夹 / 透明穹顶储蓄罐 / 白瓷猫耳招财罐 / 磨砂金扣手账本。

### ☁️ 可选云同步与个人头像（严格隔离 CVV）
- **双模式云同步**：
  - **邮箱验证码云账号**：支持 6 位邮箱验证码注册、登录、找回密码（重置密码不丢历史账本并吊销旧设备 Token），默认连接官方节点，也可切换至自建服务端；
  - **WebDAV 网盘直连**：支持自定义任意 WebDAV 服务地址与可选 AES-GCM 端到端加密上传。
- **全量偏好同步**：账本、账户自定义图标、**个人头像**（内置 12 款预设头像或相册自定义裁剪上传）、**历史记账天数 & 累计笔数**、主题皮肤、深浅色模式、桌面图标款式、余额显隐、截图识别引擎、AI Token 用量、每日提醒时间及分类记忆规则均在变更 3 秒后静默自动同步，并保留最近 **10 个云端历史快照**随时回滚。
- **芯片级隐私隔离**：储蓄卡 / 信用卡支持录入 **CVV 安全码（选填，仅存本机不同步）**，与完整卡号一同加密存放在本机安全存储区（需指纹/锁屏认证查看）；客户端导出与服务端入库双重剥离校验，确保 **CVV、完整卡号与 DeepSeek API Key 绝不上传云端**。

### 💳 多币种账户与真 3D 卡包
- **五币种精确核算**：支持 `CNY`、`HKD`、`USD`、`EUR`、`GBP`，全部按最小货币单位整数运算，杜绝浮点误差；支持手动汇率或联网获取每日参考汇率。
- **全资产类型与顺滑交互**：支持现金、储蓄卡、信用卡（额度、账单日、还款日、本机专属 CVV）、股票、基金、贵金属、加密货币、虚拟账户、负债与应收账款；支持**长按拖动排序**、**一键隐藏余额**、**右向左滑渐变红确认删除**及跨币种转账。
- **3D 物理堆叠卡包**：支持「3D 滚轮 / 扑克扇形 / 螺旋画廊」三种透视阵列、跟手全息镭射反光、机械棘轮震感、双击 **180° 翻转查看仿真 3D 卡背**与随机抽卡。

### ⚡ 智能自动记账与截图记账（Android）
- **微信 / 支付宝双通道捕获**：通过无障碍服务与通知监听捕获支付成功页、个人红包、转账及账单详情通知；通知栏支持 **「编辑详情」 / 「直接记账」** 双快捷按钮。
- **截图一键记账（本地 OCR / AI 双引擎）**：支持系统分享直接唤起；默认采用 Google ML Kit **本地离线中文 OCR**（免流量、零费用），可随时切换至 **DeepSeek 视觉 AI**。
- **查重、日期归档与分类记忆**：按实际交易日期入账；双层自动去重；可自定义商户分类记忆规则。待确认账单以圆角虚线卡片展示在合并首页顶部。

### 🤖 AI 账单分析（6 套内置提示词）与 Token 费用估算
- **6 套场景化提示词模板**：内置 `标准财务体检`、`大学生生活费管家`、`隐形开支排雷`、`极简三句话速览`、`攒钱加速教练`、`理性毒舌锐评`，支持在 AI 设置页与诊断弹窗内一键切换或自定义编辑。
- **登录用户共享 AI 免费额度（默认 10 次/月）**：未填写个人 DeepSeek API Key 的已登录云账号用户，可直接通过服务端加密代理调用共享 AI（API Key 经 `AES-256-GCM` 加密保存于服务端，绝不下发客户端），按自然月重置；管理员可在桌面 GUI 后台实时查看已用次数、单独调整单用户上限或清零本月次数。
- **连通性测试与费用仪表盘**：AI 设置页整合 API Key 一键连通性测试、截图识别引擎切换，并实时统计累计调用次数、Token 用量及 `deepseek-flash` 空闲/高峰时段人民币估算金额。

### 🔄 国内直连更新、Markdown 更新日志与零侵入演示模式
- **国内直连版本检查**：默认仅拉取约 200 字节 JSON 版本信息（无需访问 GitHub），APK 安装包通过外部高速直链分发以节省服务器流量；保留 GitHub Release 源切换。
- **更新弹窗 Markdown 渲染 & 历代版本更新内容**：内置零依赖轻量 Markdown 组件（标题、加粗、行内代码、有序/无序列表及分割线）；「我的 → 关于应用 → 更新设置」下方内置 `v1.0.0` ～ `v1.1.0` 完整更新日志；下载完成后严格校验签名证书与版本号后原地覆盖安装。
- **纯内存演示模式**：位于「我的 → 关于应用 → 演示模式」，进入、增删改与退出均不读写任何真实账本数据，且桌面小组件联动切换演示数据、自动记账自动隔离。

---

## 🖥️ 自建云同步服务端（`server/`）

仓库 `server/` 目录提供专为 **Windows Server** 设计的轻量单机同步后端（`FastAPI + SQLite WAL + AES-256-GCM 静态加密 + GZip 响应压缩`，零外部数据库依赖，无公网 Web 后台暴露面）：

- **纯 JSON 接口**：仅公开 `/`、`/api/v1/health` 与 `/api/v1/app/update` 等 API 接口，大幅降低攻击面并节省服务器月流量；
- **shadcn/ui Zinc 风格桌面 GUI（`start_gui.bat`）**：基于 Python 标准库 `tkinter`（零额外依赖），支持一键启动/停止/重启、实时状态与 JSON 预览、**应用版本发布**、**共享 AI API 密钥与月度配额管理**、SMTP 测试邮件、SQLite 在线热备份、开放注册开关、用户列表管理（仅元数据，不可解密账本明文）及实时终端日志；
- **Windows 开机自启守护**：提供 `install_winservice.ps1` / `manage_windows.ps1` / `uninstall_winservice.ps1`（自动放行防火墙端口并注册 `SYSTEM` 计划任务）；详细步骤见 [server/README.md](server/README.md)。

---

## 🛠️ 开发与构建

需要 Flutter SDK（稳定版 `3.47+`）与 Android SDK；iOS 构建需在 macOS + Xcode 环境下执行。仓库已配置 GitHub Actions（[.github/workflows/build.yml](.github/workflows/build.yml)），推送时自动执行静态检查、单元测试与双端构建验证。

```bash
flutter pub get
dart analyze
flutter test
# Android 瘦身版 Release 构建（纯 arm64-v8a + R8 裁剪 + JNI 压缩 + 调试符号剥离）
flutter build apk --release --target-platform android-arm64 --split-debug-info=build/debug-info
```

### iOS 快捷指令（iPhone / iPad 通用，无需扩展）
- **截屏一键识图记账**：快捷指令依次添加 `截屏` → `拷贝到剪贴板` → `打开 URL`（`freemyfinance://share-image?source=pasteboard`）；
- **单步直达**：`freemyfinance://scan`（识图记账）、`freemyfinance://add`（快速记账）、`freemyfinance://home`（回到首页）。

### Android 正式版签名
将 `android/key.properties.example` 复制为 `android/key.properties` 并填入自己的签名密钥配置（严禁提交密钥文件与 `key.properties`、`server/.env`、`server/frpc.toml`、`server/data/`）。GitHub Actions 同样支持通过 Secrets（`ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`）自动完成签名。未配置正式签名时，Release 构建不会回退使用调试密钥。

---

## 📄 许可证与声明

- 项目源代码采用 [GPL-3.0-only](LICENSE) 许可证开源。
- 卡面目录预览图按需自 AirCards 联网加载，其中的银行卡面图案、品牌名称及商标权利归对应发卡机构与权利人所有，不包含在本项目开源许可证范围内。
