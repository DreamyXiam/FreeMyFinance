# FreeMyFinance 云同步服务端（Windows Server + 桌面 GUI 版）

专为 **Windows Server** 打造的超轻量云账号与多端双向同步后端（对应客户端 `v1.2.0`，同时兼容旧版 `v1.1.1`）。
- **纯 JSON API**（无公网 Web HTML 管理后台，降低攻击面；保留健康检查、更新检测、卡面库 `/api/v1/cards` 与汇率 `/api/v1/rates` 接口）。
- **默认开启 GZip 响应压缩与 SQLite WAL 模式**：同步请求与版本检查大幅省流，写入使用 `BEGIN IMMEDIATE` + `409` 版本号冲突保护，支持多设备并发双向同步。
- **HTTPS 双栈与纯 IP SSL 自动续期**：内置 `ssl_manager.py`（通过 `simple-acme` / `wacs.exe` 申请与续期 Let's Encrypt `shortlived` 纯 IP 证书），支持 `HTTPS :4434` 与旧版 `HTTP :4433` 并行运行。
- **每日汇率固化与卡面库推送**：每日汇率持久化至 SQLite 并每 6 小时自动刷新；`card_catalog.json` 托管在服务端，GUI 支持在线新增及 JSON/CSV 批量导入卡面。
- **内置桌面 GUI 控制面板（`start_gui.bat`）**：一键启停/重启服务、可滚动总览面板、测试用户定向推送更新、共享 AI 密钥与月度配额管理、用户 App 版本与登录 IP（地域）展示、WebDAV 自动备份状态监控、热备份与 SMTP 测试邮件。

---

## Windows Server 快速部署（3 步）

1. 解压 `server` 文件夹到服务器固定目录（例如 `C:\FreeMyFinance\server`）。
2. 双击运行 **`start_gui.bat`**：
   - 首次会自动创建 `.venv` 虚拟环境、安装依赖并生成 `.env`；
   - 在 GUI 界面点击 **「打开 .env」**，填好 `HOST=0.0.0.0`、监听端口与 `SMTP_*` 发信配置后保存。
3. 在云安全组与 Windows 防火墙放行对应 TCP 端口（如 `4433` / `4434` 及 ACME 续期所需 `80` 端口），然后在 GUI 点击 **「启动服务」**！

> 如需关闭远程桌面后依旧开机自启后台守护，也可在管理员 PowerShell 运行 `.\install_winservice.ps1`；GUI 打开后会自动接管查看同一服务的在线状态与日志。
