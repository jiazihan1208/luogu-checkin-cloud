# luogu-checkin-cloud

洛谷每日自动打卡。**GitHub Actions 云端主跑，本地 Windows 任务计划备份。**

## 云端主跑（GitHub Actions）

- 每天 `13 0 * * *`（UTC）= 北京时间 **08:13** 自动运行，避开整点拥堵。
- 在 Actions 页面可手动 `Run workflow` 立即试跑。
- 必须配置仓库 Secret：Settings → Secrets and variables → Actions → New repository secret，名称 `LUOGU_COOKIE`，值填洛谷网页登录后的完整 Cookie。
- 公开仓库 Actions 免费不限时长；私有仓库也有每月 2000 分钟免费额度，这个任务每天只跑几秒。
- 注意：GitHub Actions 的 cron 是尽力而为，可能延迟几分钟到几十分钟，极端情况会跳过；仓库连续 60 天无活动会自动停用定时工作流，偶尔 commit 或手动触发一次即可保持活跃。
- 如果日志提示 Cookie 失效，重新登录洛谷复制 Cookie，更新 `LUOGU_COOKIE` Secret 即可。

## 本地备份（Windows 任务计划）

原本地方案保留作备份：

- `luogu_checkin.ps1`：系统自带 PowerShell + `curl.exe`，每天 08:05 主跑、15:00 补跑。
- `cookie.txt`：本地 Cookie（已被 `.gitignore` 忽略，不会入库）。
- `scripts/register-task.ps1`：注册计划任务 `LuoguCheckin`。

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\register-task.ps1
Get-ScheduledTask -TaskName LuoguCheckin
Start-ScheduledTask -TaskName LuoguCheckin
Get-ScheduledTaskInfo -TaskName LuoguCheckin
```

## 文件

| 路径 | 作用 |
|---|---|
| `.github/workflows/checkin.yml` | 云端主跑 Actions |
| `luogu_checkin.py` | 云端 Python 打卡脚本 |
| `requirements.txt` | Python 依赖 `requests` |
| `luogu_checkin.ps1` | 本地备份 PowerShell 打卡脚本 |
| `scripts/register-task.ps1` | 注册 Windows 本地计划任务 |
| `cookie.example.txt` | 本地 Cookie 模板 |
| `.gitignore` | 忽略 `cookie.txt`、`checkin.log`、缓存 |

## 打卡判定逻辑

先看登录态再看 code，不把 Cookie 失效误判成功。`code=201` 同时对应「已打卡」和「请登录」，必须看 message：

1. 非 JSON / 缺 `code`：失败，退避重试 3 次
2. message 含「登录」：Cookie 失效，不重试
3. `code == 200`：成功
4. `code == 201` 且 message 含已打卡/已签到类词：今天已打过，按成功处理
5. 其余：失败，记录原始 code/message

> 本地 PowerShell 5.1 的 `Invoke-RestMethod` 会遇到鉴权异常，所以本地脚本改用系统 `curl.exe` 发请求再 `ConvertFrom-Json` 解析。
