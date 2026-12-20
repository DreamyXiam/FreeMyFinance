<#
.SYNOPSIS
  停止并卸载 FreeMyFinance 开机自启后台任务（若当前非管理员窗口则自动提权；保留 data/ 数据库与备份文件不删除）。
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
$TaskName = 'FreeMyFinance-SyncServer'
$Existing = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if (-not $Existing) {
    Write-Host "未检测到已注册的后台任务：$TaskName" -ForegroundColor Yellow
    exit 0
}

Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
Remove-NetFirewallRule -DisplayName 'FreeMyFinance-SyncServer-Port' -ErrorAction SilentlyContinue
Write-Host "✅ 已停止并移除后台守护任务与防火墙规则：$TaskName（server\data 下的数据库与热备文件已完整保留）。" -ForegroundColor Green
