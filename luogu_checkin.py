#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""洛谷每日打卡：GitHub Actions 云端主跑，本地任务计划备份。

Cookie 来源优先级：
  1. 环境变量 LUOGU_COOKIE（云端 Actions / 临时注入）
  2. 脚本同目录 cookie.txt（本地长期使用）

退出码：0 成功，1 失败（含 Cookie 失效、请求异常）。
"""
import json
import os
import sys
import time
from pathlib import Path

import requests

BASE = Path(__file__).resolve().parent
COOKIE_FILE = BASE / "cookie.txt"
LOG_FILE = BASE / "checkin.log"
PUNCH_URL = "https://www.luogu.com.cn/index/ajax_punch"
TIMEOUT = 20
MAX_RETRY = 3
MAX_LOG_BYTES = 1024 * 1024
LOG_TAIL = 200

HEADERS = {
    "User-Agent": ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                   "AppleWebKit/537.36 (KHTML, like Gecko) "
                   "Chrome/120.0.0.0 Safari/537.36"),
    "Referer": "https://www.luogu.com.cn/",
    "Origin": "https://www.luogu.com.cn",
    "Accept": "*/*",
    "Accept-Language": "zh-CN,zh;q=0.9",
}

# code=201 同时对应“已打卡(成功)”和“请登录(失效)”；登录失效优先判定。
DONE_HINTS = ("已经打过卡", "已打", "已经打卡", "今日已签到", "已签到", "已经签到", "签过到")
LOGIN_HINTS = ("登录",)


def load_cookie():
    cookie = os.environ.get("LUOGU_COOKIE", "").strip()
    if cookie:
        return cookie, "env"
    if COOKIE_FILE.exists():
        return COOKIE_FILE.read_text(encoding="utf-8").strip(), "file"
    return "", "none"


def log(msg: str) -> None:
    line = f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] {msg}"
    print(line)
    try:
        if LOG_FILE.exists() and LOG_FILE.stat().st_size > MAX_LOG_BYTES:
            lines = LOG_FILE.read_text(encoding="utf-8").splitlines()
            LOG_FILE.write_text("\n".join(lines[-LOG_TAIL:]) + "\n", encoding="utf-8")
        with LOG_FILE.open("a", encoding="utf-8") as f:
            f.write(line + "\n")
    except OSError:
        pass


def parse(body_text: str):
    try:
        data = json.loads(body_text)
    except ValueError:
        return False, "non-json", f"响应非 JSON：{body_text[:200]}"
    code = data.get("code")
    message = data.get("message", "") or ""
    if code is None:
        return False, "bad-json", f"缺少 code：{body_text[:200]}"
    if any(h in message for h in LOGIN_HINTS):
        return False, "cookie", f"Cookie 失效（{code}：{message}），请更新 cookie.txt 或 Secret LUOGU_COOKIE"
    if code == 200:
        more = data.get("more") or {}
        html = more.get("html", "") or ""
        return True, "ok", html or "打卡成功"
    if code == 201 and any(h in message for h in DONE_HINTS):
        return True, "ok", message
    return False, "fail", f"打卡失败 code={code} message={message} 原始={data}"


def punch_once(cookie: str):
    headers = dict(HEADERS)
    headers["Cookie"] = cookie
    try:
        resp = requests.get(PUNCH_URL, headers=headers, timeout=TIMEOUT)
    except requests.exceptions.RequestException as e:
        return None, None, f"请求异常: {e}"
    return resp.status_code, resp.text, None


def main() -> int:
    cookie, source = load_cookie()
    if not cookie:
        log("[错误] 未提供 Cookie：请设置环境变量 LUOGU_COOKIE，或在脚本同目录放 cookie.txt")
        return 1

    last_status, last_body, last_err = None, None, None
    for i in range(1, MAX_RETRY + 1):
        status, body, err = punch_once(cookie)
        last_status, last_body, last_err = status, body, err
        if err:
            reason, ok, info = "net", False, err
        else:
            ok, reason, info = parse(body)
            if reason in ("cookie", "fail", "ok"):
                break
        if i < MAX_RETRY:
            time.sleep(3 * i)

    if last_err:
        ok, info = False, last_err
    elif last_body is not None:
        ok, _reason, info = parse(last_body)
    else:
        ok, info = False, "请求异常：空响应"

    tag = "成功" if ok else "失败"
    log(f"来源={source} http={last_status} 结果={tag} {info}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
