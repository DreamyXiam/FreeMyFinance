# FreeMyFinance 云同步服务端（Windows Server 公网直连 + 桌面 GUI 版）

专为 **Windows Server 2022 + 公网 IP（`sync.dexyumc0.bond:4433`）** 打造的超轻量云账号与账本同步后端。
- **纯 JSON API**（已移除 Web HTML 管理后台页面，公网零后台暴露面；仅保留 `/`、`/api/v1/health` 与 `/api/v1/app/update` 检测 JSON）。
- **默认开启 GZip 响应压缩**：同步请求与版本检查大幅省流，20GB/月流量可轻松承载上百名活跃用户。
- **内置桌面 GUI 控制面板（`start_gui.bat`）**：一键启停/重启服务、实时查看状态与 JSON、发布国内直连更新版本、管理用户与热备份、发送 SMTP 测试邮件。

---

## Windows Server 快速部署（3 步）

1. 解压 `server` 文件夹到服务器（例如 `C:\Users\Administrator\Desktop\server`）。
2. 双击运行 **`start_gui.bat`**：
   - 首次会自动创建 `.venv` 虚拟环境、安装依赖并生成 `.env`；
   - 在 GUI 界面点击 **「打开 .env 配置」**，填好 `SMTP_HOST` / `SMTP_USER` / `SMTP_PASS` 后保存（默认已配置为 `HOST=0.0.0.0`、`PORT=4433`、`FMF_DISABLE_FRPC=1`）。
3. 放行端口 **TCP `4433`**（阿里云安全组 + Windows 防火墙），然后在 GUI 点击 **「启动服务」**！

> 如需无登录窗口开机自启后台守护，也可在管理员 PowerShell 运行 `.\install_winservice.ps1`（它会自动放行防火墙端口 `4433`）；GUI 打开后会自动接管查看同一服务的在线状态与日志。

---

## 20GB/月流量省流提醒
- **APK 安装包请放外部高速直链（如 `https://cloud.sitmc.club/.../*.apk`）**，在 GUI「应用版本发布」表单中填写版本号与外链直链即可。
- 客户端更新检查直接请求 `http://sync.dexyumc0.bond:4433/api/v1/app/update`（仅 ~200 字节 JSON），不再依赖 GitHub。
