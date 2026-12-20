<#
.SYNOPSIS
  在 Windows / Windows Server 上将 FreeMyFinance 云同步服务端注册为开机自启后台守护服务（若当前非管理员窗口，自动弹窗申请提权）。
#>

$IsAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)
if (-not $IsAdmin) {
    Write-Host "当前窗口未以管理员身份运行，正在自动弹出 UAC 管理员提权窗口..." -ForegroundColor Yellow
    $ShellExe = if (Get-Command pwsh -ErrorAction SilentlyContinue) { 'pwsh.exe' } else { 'powershell.exe' }
    Start-Process -FilePath $ShellExe -Verb RunAs -ArgumentList @(
        '-NoExit',
        '-ExecutionPolicy', 'Bypass',
        '-File', "`"$PSCommandPath`""
    )
    exit 0
}

$ErrorActionPreference = 'Stop'
$ServerDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
$VenvPython = Join-Path $ServerDir '.venv\Scripts\python.exe'
$AppScript  = Join-Path $ServerDir 'app.py'
$EnvFile    = Join-Path $ServerDir '.env'

if (-not (Test-Path $VenvPython)) {
    Write-Host "[1/3] 正在初始化 Python 虚拟环境与依赖..." -ForegroundColor Cyan
    Push-Location $ServerDir
    if (Get-Command py -ErrorAction SilentlyContinue) {
        py -m venv .venv
    } else {
        python -m venv .venv
    }
    & $VenvPython -m pip install -r requirements.txt
    Pop-Location
} else {
    Write-Host "[1/3] 正在校验依赖完整性..." -ForegroundColor Cyan
    & $VenvPython -m pip install -r (Join-Path $ServerDir 'requirements.txt') -q
}

if (-not (Test-Path $EnvFile)) {
    Copy-Item (Join-Path $ServerDir '.env.example') $EnvFile
    Write-Warning "已自动创建 $EnvFile ，请确认填好 SMTP 发信邮箱配置（修改 .env 后执行 .\manage_windows.ps1 restart 即可生效）！"
}

Write-Host "[2/3] 正在预初始化数据库与安全密钥..." -ForegroundColor Cyan
Push-Location $ServerDir
$InfoJson = & $VenvPython -c "import json, app; s=app.get_settings(); print(json.dumps({'host': s.host, 'port': s.port, 'admin': s.admin_password, 'log': str(s.log_file)}))"
Pop-Location
$Info = $InfoJson | ConvertFrom-Json

$FwRuleName = 'FreeMyFinance-SyncServer-Port'
Remove-NetFirewallRule -DisplayName $FwRuleName -ErrorAction SilentlyContinue
if ($Info.host -eq '0.0.0.0') {
    New-NetFirewallRule -DisplayName $FwRuleName -Direction Inbound -Action Allow -Protocol TCP -LocalPort ([int]$Info.port) -Profile Any | Out-Null
    Write-Host "   已自动放行 Windows 防火墙入站端口 TCP $($Info.port)（专用+公用网络）" -ForegroundColor DarkCyan
}

$TaskName = 'FreeMyFinance-SyncServer'
Write-Host "[3/3] 正在注册并启动 Windows 后台守护计划任务 $TaskName ..." -ForegroundColor Cyan

$Existing = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($Existing) {
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
}

$Action = New-ScheduledTaskAction -Execute $VenvPython -Argument "`"$AppScript`"" -WorkingDirectory $ServerDir
$Trigger = New-ScheduledTaskTrigger -AtStartup
$Settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 999 `
    -RestartInterval (New-TimeSpan -Minutes 1)

Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Settings $Settings -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName

Start-Sleep -Seconds 3
try {
    $Health = Invoke-RestMethod -Uri "http://127.0.0.1:$($Info.port)/api/v1/health" -TimeoutSec 5
    if ($Health.ok) {
        Write-Host "`n✅ FreeMyFinance 云同步服务端已在后台启动并通过健康检查！" -ForegroundColor Green
    }
} catch {
    Write-Warning "任务已启动，正在等待端口初始化，请稍后运行 .\manage_windows.ps1 status 查看日志。"
}

Write-Host "   - 本机状态页：  http://127.0.0.1:$($Info.port)/"
Write-Host "   - 运维管理后台：http://127.0.0.1:$($Info.port)/admin"
Write-Host "   - 管理员密钥：  $($Info.admin)" -ForegroundColor Yellow
Write-Host "   - 运行日志路径：$($Info.log)"
Write-Host "   - 日常运维命令：.\manage_windows.ps1 status | restart | logs | backup"
