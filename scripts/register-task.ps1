# 注册 Windows 任务计划：每天 08:05 主打卡，15:00 当天补跑一次（本地备份，系统自带 PowerShell）。
# 错过触发时间会在开机后尽快补跑，待机(S3)可被唤醒。
# 用法：在 PowerShell 中执行本脚本；仓库移动后需重跑刷新脚本绝对路径。

$ErrorActionPreference = "Stop"

$TaskName  = "LuoguCheckin"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot  = Split-Path -Parent $ScriptDir
$Entry     = Join-Path $RepoRoot "luogu_checkin.ps1"

$PowerShell = (Get-Command powershell).Source

$Action = New-ScheduledTaskAction -Execute $PowerShell `
    -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$Entry`"" `
    -WorkingDirectory $RepoRoot

# 08:05 主跑；15:00 当天补跑（早上失败/未开机时再试一次）。
$Trigger = @(
    (New-ScheduledTaskTrigger -Daily -At "08:05"),
    (New-ScheduledTaskTrigger -Daily -At "15:00")
)

# WakeToRun：从待机(S3)唤醒；休眠一般无法被任务计划唤醒，需 BIOS RTC Alarm 兜底。
# StartWhenAvailable：错过触发时间后尽快补跑一次。
# RestartCount/RestartInterval：单次失败后任务计划级重启 2 次，间隔 1 分钟。
# ExecutionTimeLimit：单次运行最长 20 分钟，到点强制结束。
$Settings = New-ScheduledTaskSettingsSet -WakeToRun -StartWhenAvailable `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -RestartCount 2 -RestartInterval (New-TimeSpan -Minutes 1) `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 20)

Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger `
    -Settings $Settings -Description "洛谷每日自动打卡（本地备份）" -Force

Write-Host "已注册任务 $TaskName，每日 08:05 主跑、15:00 补跑。"
Write-Host "查看任务：Get-ScheduledTask -TaskName $TaskName"
Write-Host "立即试跑：Start-ScheduledTask -TaskName $TaskName"
