# luogu_checkin.ps1 — 本地备份打卡（系统自带 PowerShell，curl.exe 后端，5.1 兼容）
# Cookie 来源优先级：环境变量 LUOGU_COOKIE > 同目录 cookie.txt
# 退出码：0 成功，1 失败（含 Cookie 失效、请求异常）。

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$Base = Split-Path -Parent $MyInvocation.MyCommand.Path
$CookieFile = Join-Path $Base 'cookie.txt'
$LogFile = Join-Path $Base 'checkin.log'
$Url = 'https://www.luogu.com.cn/index/ajax_punch'
$MaxRetry = 3

function Write-Log([string]$Msg) {
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Msg
    # 日志轮转：超 1MB 保留最后 200 行
    if (Test-Path $LogFile) {
        $fi = Get-Item $LogFile
        if ($fi.Length -gt 1MB) {
            $tail = Get-Content $LogFile -Tail 200
            Set-Content -Path $LogFile -Value $tail -Encoding UTF8
        }
    }
    Write-Output $line
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}

# 读取 Cookie
$cookie = $env:LUOGU_COOKIE
$cookieSource = 'env'
if ([string]::IsNullOrWhiteSpace($cookie) -and (Test-Path $CookieFile)) {
    $cookie = (Get-Content $CookieFile -Raw -Encoding UTF8).Trim()
    $cookieSource = 'file'
}
if ([string]::IsNullOrWhiteSpace($cookie)) {
    Write-Log '[错误] 未提供 Cookie：设置环境变量 LUOGU_COOKIE，或在脚本同目录放 cookie.txt'
    exit 1
}

$ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'

# code=201 有两种相反含义：“已打卡”是成功，“请登录”是 Cookie 失效。
# 判定时登录失效优先（保守：不把失效误判成成功）。
$doneHints  = @('已经打过卡', '已打', '已经打卡', '今日已签到', '已签到', '已经签到', '签过到')
$loginHints = @('登录')

function Invoke-Punch {
    $curlArgs = @(
        '-s', '-m', '20',
        '-H', "User-Agent: $ua",
        '-H', 'Referer: https://www.luogu.com.cn/',
        '-H', 'Origin: https://www.luogu.com.cn',
        '-H', 'Accept: */*',
        '-H', 'Accept-Language: zh-CN,zh;q=0.9',
        '-H', "Cookie: $cookie",
        '-w', "`n%{http_code}",
        $Url
    )
    $out = (& curl.exe @curlArgs) -join "`n"
    $exit = $LASTEXITCODE
    $parts = $out -split "`n"
    $http = $parts[$parts.Count - 1].Trim()
    $body = ($parts[0..($parts.Count - 2)] -join "`n").Trim()
    return [pscustomobject]@{ Exit = $exit; Http = $http; Body = $body }
}

function Parse-Result([string]$body) {
    $resp = $null
    try { $resp = $body | ConvertFrom-Json } catch {
        return @{ Ok = $false; Reason = 'non-json'; Info = "响应非 JSON：$body" }
    }
    $code = $resp.code
    $message = [string]$resp.message
    if ($null -eq $code) {
        return @{ Ok = $false; Reason = 'bad-json'; Info = "缺少 code：$body" }
    }
    # 登录失效优先
    if ($loginHints | Where-Object { $message -like "*$_*" }) {
        return @{ Ok = $false; Reason = 'cookie'; Info = "Cookie 失效（$code：$message），请更新 cookie.txt 或 Secret LUOGU_COOKIE" }
    }
    if ($code -eq 200) {
        $more = $resp.more
        $html = if ($null -ne $more) { [string]$more.html } else { '' }
        $text = if ($html) { $html } else { '打卡成功' }
        return @{ Ok = $true; Reason = 'ok'; Info = $text }
    }
    if ($code -eq 201 -and ($doneHints | Where-Object { $message -like "*$_*" })) {
        return @{ Ok = $true; Reason = 'ok'; Info = $message }
    }
    return @{ Ok = $false; Reason = 'fail'; Info = "打卡失败 code=$code message=$message 原始=$body" }
}

# 重试：网络错误 / 非 JSON / 结构异常重试；Cookie 失效与接口明确失败不重试。
$last = $null
for ($i = 1; $i -le $MaxRetry; $i++) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $r = Invoke-Punch
    $sw.Stop()
    $last = $r

    if ($r.Exit -eq 0 -and -not [string]::IsNullOrWhiteSpace($r.Body)) {
        $parsed = Parse-Result $r.Body
        if ($parsed.Reason -eq 'cookie' -or $parsed.Reason -eq 'fail' -or $parsed.Reason -eq 'ok') {
            break
        }
    }

    Write-Log ("第 {0}/{1} 次未成功：curlExit={2} http={3} 耗时={4}ms" -f $i, $MaxRetry, $r.Exit, $r.Http, [int]$sw.ElapsedMilliseconds)
    if ($i -lt $MaxRetry) { Start-Sleep -Seconds (3 * $i) }
}

if ($null -ne $last -and -not [string]::IsNullOrWhiteSpace($last.Body)) {
    $final = Parse-Result $last.Body
} else {
    $final = @{ Ok = $false; Reason = 'empty'; Info = '请求异常：curl 返回空响应' }
    $last = [pscustomobject]@{ Http = '-' }
}

$tag = if ($final.Ok) { '成功' } else { '失败' }
Write-Log ("来源={0} http={1} 结果={2} {3}" -f $cookieSource, $last.Http, $tag, $final.Info)
if ($final.Ok) { exit 0 } else { exit 1 }
