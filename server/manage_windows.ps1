<#
.SYNOPSIS
  FreeMyFinance Windows / Windows Server 日常运维工具（自动读取 .env 端口，支持非管理员查看状态，启停操作自动 UAC 提权）。
.EXAMPLE
  .\manage_windows.ps1 status
  .\manage_windows.ps1 restart
  .\manage_windows.ps1 logs
  .\manage_windows.ps1 backup
#>
param(
    [ValidateSet('status', 'restart', 'stop', 'start', 'logs', 'password', 'backup')]
    [string]$Action = 'status',
    [switch]$ElevatedWait
)

$ErrorActionPreference = 'Stop'
$ServerDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
$TaskName   = 'FreeMyFinance-SyncServer'
$VenvPython = Join-Path $ServerDir '.venv\Scripts\python.exe'
$EnvFile    = Join-Path $ServerDir '.env'
$SecretFile = Join-Path $ServerDir 'data\.server_secrets.json'
$LogFile    = Join-Path $ServerDir 'data\logs\sync_server.log'

$IsAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

# restart / stop / start 操作 SYSTEM 计划任务必须具备管理员权限，非管理员窗口自动 UAC 提权
if ($Action -in @('restart', 'stop', 'start') -and (-not $IsAdmin)) {
    Write-Host "启停 SYSTEM 级后台任务需要管理员权限，正在自动弹出 UAC 确认框..." -ForegroundColor Yellow
    $ShellExe = if (Get-Command pwsh -ErrorAction SilentlyContinue) { 'pwsh.exe' } else { 'powershell.exe' }
    Start-Process -FilePath $ShellExe -Verb RunAs -Wait -ArgumentList @(
        '-ExecutionPolicy', 'Bypass',
        '-File', "`"$PSCommandPath`"",
        '-Action', $Action,
        '-ElevatedWait'
    )
    if ($Action -eq 'restart') {
        & $PSCommandPath -Action status
    }
    exit 0
}

function Get-EnvConfig {
    $cfg = @{ HOST = '127.0.0.1'; PORT = '8765'; FMF_ADMIN_PASSWORD = '' }
    if (Test-Path $EnvFile) {
        foreach ($raw in (Get-Content $EnvFile -Encoding UTF8)) {
            $line = $raw.Trim()
            if (-not $line -or $line.StartsWith('#') -or (-not $line.Contains('='))) { continue }
            $parts = $line.Split('=', 2)
            $k = $parts[0].Trim()
            $v = $parts[1].Trim().Trim('"').Trim("'")
            if ($k) { $cfg[$k] = $v }
        }
    }
    return $cfg
}

function Show-SecretsInfo($cfg) {
    if ($cfg['FMF_ADMIN_PASSWORD']) {
        Write-Host "运维后台管理员密钥: (使用 .env 中你自定义的 FMF_ADMIN_PASSWORD)" -ForegroundColor Yellow
        return
    }
    if (Test-Path $SecretFile) {
        $sec = Get-Content $SecretFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($sec.admin_password) {
            Write-Host "运维后台管理员密钥 (自动生成): $($sec.admin_password)" -ForegroundColor Yellow
            return
        }
    }
    Write-Host "运维后台管理员密钥: 首次启动服务后自动生成于 data\.server_secrets.json"
}

$EnvCfg = Get-EnvConfig
$Port   = if ($EnvCfg['PORT']) { $EnvCfg['PORT'] } else { '8765' }
$BindHost = if ($EnvCfg['HOST']) { $EnvCfg['HOST'] } else { '127.0.0.1' }

switch ($Action) {
    'status' {
        Write-Host "=== FreeMyFinance 云同步服务端状态 ===" -ForegroundColor Cyan
        Write-Host "配置监听地址:  ${BindHost}:${Port}"

        $httpOnline = $false
        try {
            $rawResp = Invoke-WebRequest -Uri "http://127.0.0.1:${Port}/api/v1/health" -UseBasicParsing -TimeoutSec 4
            $h = [System.Text.Encoding]::UTF8.GetString($rawResp.RawContentStream.ToArray()) | ConvertFrom-Json
            $httpOnline = $true
            Write-Host "HTTP 健康检查: ✅ 在线运行中 (版本 v$($h.version), 开放注册=$($h.allow_registration), 已运行 $($h.uptime_seconds)s)" -ForegroundColor Green
            if ($h.frpc -and $h.frpc.enabled) {
                $frpColor = if ($h.frpc.connected) { 'Green' } else { 'Yellow' }
                $frpIcon  = if ($h.frpc.connected) { '✅' } else { '⏳' }
                Write-Host "FRP 内网穿透:  $frpIcon $($h.frpc.last_message)" -ForegroundColor $frpColor
            }
            Write-Host "本机状态主页:  http://127.0.0.1:${Port}/"
            Write-Host "本机管理后台:  http://127.0.0.1:${Port}/admin"
        } catch {
            Write-Host "HTTP 健康检查: ❌ 端口 ${Port} 未响应 ($($_.Exception.Message))" -ForegroundColor Red
        }

        $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        if ($task) {
            $info = Get-ScheduledTaskInfo -TaskName $TaskName
            Write-Host "计划任务状态:  $($task.State) (上次运行: $($info.LastRunTime))"
        } elseif (-not $IsAdmin) {
            if ($httpOnline) {
                Write-Host "计划任务状态:  SYSTEM 后台任务运行中 (普通权限窗口隐藏任务详情，管理员窗口可见)" -ForegroundColor DarkCyan
            } else {
                Write-Host "计划任务状态:  当前为普通权限窗口无法读取 SYSTEM 任务，或尚未运行 .\install_winservice.ps1" -ForegroundColor Yellow
            }
        } else {
            Write-Host "计划任务状态:  未注册 (可运行 .\install_winservice.ps1 注册开机自启守护)" -ForegroundColor Yellow
        }

        Show-SecretsInfo $EnvCfg
        if (Test-Path $LogFile) {
            Write-Host "`n--- 最近 15 行运行日志 ($LogFile) ---" -ForegroundColor Cyan
            Get-Content $LogFile -Tail 15 -Encoding UTF8
        }
    }
    'password' {
        Show-SecretsInfo $EnvCfg
    }
    'logs' {
        if (-not (Test-Path $LogFile)) {
            Write-Warning "日志文件尚不存在：$LogFile"
            exit 0
        }
        Write-Host "正在实时追踪日志（按 Ctrl+C 退出）：$LogFile" -ForegroundColor Cyan
        Get-Content $LogFile -Tail 40 -Wait -Encoding UTF8
    }
    'restart' {
        Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        # 确保旧监听端口上的 python 进程彻底退出后再拉起新配置
        Get-CimInstance Win32_Process -Filter "Name = 'python.exe' OR Name = 'frpc.exe'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -and ($_.CommandLine -like "*$ServerDir*app.py*" -or $_.CommandLine -like "*$ServerDir*") } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Seconds 2
        Start-ScheduledTask -TaskName $TaskName
        Start-Sleep -Seconds 3
        Write-Host "✅ 已使用最新 .env 配置重启后台任务 $TaskName" -ForegroundColor Green
    }
    'stop' {
        Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        Get-CimInstance Win32_Process -Filter "Name = 'python.exe' OR Name = 'frpc.exe'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -and ($_.CommandLine -like "*$ServerDir*app.py*" -or $_.CommandLine -like "*$ServerDir*") } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Write-Host "⏹ 已停止后台任务 $TaskName" -ForegroundColor Yellow
    }
    'start' {
        Start-ScheduledTask -TaskName $TaskName
        Start-Sleep -Seconds 3
        Write-Host "▶ 已启动后台任务 $TaskName" -ForegroundColor Green
    }
    'backup' {
        if (-not (Test-Path $VenvPython)) {
            Write-Error "未找到虚拟环境 $VenvPython"
        }
        Push-Location $ServerDir
        & $VenvPython -c "import app; p = app.perform_sqlite_hot_backup(); print('备份成功:', p)"
        Pop-Location
    }
}
