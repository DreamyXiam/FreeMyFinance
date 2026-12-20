# FreeMyFinance 云同步服务端（Windows Server + 桌面 GUI 版）

专为 **Windows Server** 打造的超轻量云账号与账本同步后端。
- **纯 JSON API**（已移除 Web HTML 管理后台页面，公网零后台暴露面；仅保留健康检查与精简更新检测 JSON 接口）。
- **默认开启 GZip 响应压缩**：同步请求与版本检查大幅省流。
- **内置桌面 GUI 控制面板（`start_gui.bat`）**：一键启停/重启服务、实时查看状态与 JSON、发布国内直连更新版本、管理共享 AI 密钥与用户月度配额、热备份与 SMTP 测试邮件。

---

## Windows Server 快速部署（3 步）

1. 解压 `server` 文件夹到服务器固定目录（例如 `C:\FreeMyFinance\server`）。
2. 双击运行 **`start_gui.bat`**：
   - 首次会自动创建 `.venv` 虚拟环境、安装依赖并生成 `.env`；
   - 在 GUI 界面点击 **「打开 .env」**，填好 `HOST=0.0.0.0`、监听端口与 `SMTP_*` 发信配置后保存。
3. 在云安全组与 Windows 防火墙放行对应 TCP 端口，然后在 GUI 点击 **「启动服务」**！

> 如需关闭远程桌面后依旧开机自启后台守护，也可在管理员 PowerShell 运行 `.\install_winservice.ps1`；GUI 打开后会自动接管查看同一服务的在线状态与日志。
