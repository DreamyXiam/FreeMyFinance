@echo off
chcp 65001 >nul
cd /d "%~dp0"

echo ==========================================================
echo   FreeMyFinance 云同步服务端 (Windows Server 交互启动)
echo ==========================================================

if not exist ".venv\Scripts\python.exe" (
    echo [1/3] 正在创建 Python 虚拟环境 .venv ...
    where py >nul 2>nul
    if not errorlevel 1 (
        py -m venv .venv
    ) else (
        python -m venv .venv
    )
    if errorlevel 1 (
        echo [错误] 未检测到 Python 3.10+，请先安装 Python 并勾选 Add python.exe to PATH。
        pause
        exit /b 1
    )
)

echo [2/3] 正在检查并安装依赖 ...
".venv\Scripts\python.exe" -m pip install -r requirements.txt -q

if not exist ".env" (
    copy ".env.example" ".env" >nul
    echo.
    echo [提示] 已自动创建 server\.env 配置文件！
    echo        请填写 SMTP 发信邮箱与授权码（若仅本地测试可将 FMF_DEV_MODE 改为 1），保存后重新双击本脚本。
    notepad ".env"
    exit /b 0
)

echo [3/3] 正在初始化密钥并启动服务 ...
".venv\Scripts\python.exe" -c "import app; s=app.get_settings(); print(f'\n  状态主页:   http://127.0.0.1:{s.port}/\n  更新接口:   http://127.0.0.1:{s.port}/api/v1/app/update\n  运维后台:   http://127.0.0.1:{s.port}/admin\n  后台密钥:   {s.admin_password}\n  日志文件:   {s.log_file}\n')"
".venv\Scripts\python.exe" app.py
pause
