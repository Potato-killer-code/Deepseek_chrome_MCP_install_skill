#!/usr/bin/env python3
"""百度 OCR 助手：图片/截图 -> 文本（用于文字密集的图片，比视觉模型更准）。

用法:
    python3 baidu_ocr.py <图片路径>
    python3 baidu_ocr.py <图片路径> --accurate   # 高精度版（需在百度智能云开通）

密钥来源（二选一）:
    1. 环境变量 BAIDU_OCR_API_KEY / BAIDU_OCR_SECRET_KEY
    2. ~/.hermes/scripts/ocr_keys.json  {"api_key": "...", "secret_key": "..."}

access_token 缓存于 ~/.hermes/cache/baidu_ocr_token.json（有效期30天，自动续）。
"""
import argparse
import base64
import json
import os
import sys
import time
import urllib.request
import urllib.parse

KEYS_FILE = os.path.expanduser("~/.hermes/scripts/ocr_keys.json")
TOKEN_CACHE = os.path.expanduser("~/.hermes/cache/baidu_ocr_token.json")
TOKEN_TTL = 29 * 24 * 3600  # 29天（官方30天有效）


def load_keys():
    api_key = os.environ.get("BAIDU_OCR_API_KEY")
    secret = os.environ.get("BAIDU_OCR_SECRET_KEY")
    if (not api_key or not secret) and os.path.exists(KEYS_FILE):
        try:
            d = json.load(open(KEYS_FILE, encoding="utf-8"))
            api_key = api_key or d.get("api_key")
            secret = secret or d.get("secret_key")
        except Exception:
            pass
    if not api_key or not secret:
        sys.exit("ERROR: 缺少密钥。设置环境变量 BAIDU_OCR_API_KEY/BAIDU_OCR_SECRET_KEY "
                 "或写入 %s" % KEYS_FILE)
    return api_key, secret


def http_json(url, data=None, headers=None, timeout=30):
    req = urllib.request.Request(url, data=data, headers=headers or {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def get_token(api_key, secret):
    if os.path.exists(TOKEN_CACHE):
        try:
            t = json.load(open(TOKEN_CACHE, encoding="utf-8"))
            if t.get("expires_at", 0) > time.time() + 3600:
                return t["access_token"]
        except Exception:
            pass
    url = ("https://aip.baidubce.com/oauth/2.0/token?grant_type=client_credentials"
           "&client_id=%s&client_secret=%s" % (api_key, secret))
    d = http_json(url)
    if "access_token" not in d:
        sys.exit("ERROR: 获取 access_token 失败: %s" % d)
    os.makedirs(os.path.dirname(TOKEN_CACHE), exist_ok=True)
    json.dump({"access_token": d["access_token"],
               "expires_at": time.time() + TOKEN_TTL},
              open(TOKEN_CACHE, "w"))
    return d["access_token"]


def ocr(path, accurate):
    api_key, secret = load_keys()
    token = get_token(api_key, secret)
    with open(path, "rb") as f:
        b64 = base64.b64encode(f.read()).decode()
    endpoints = ["accurate_basic", "general_basic"] if accurate else ["general_basic"]
    last_err = None
    for ep in endpoints:
        url = "https://aip.baidubce.com/rest/2.0/ocr/v1/%s?access_token=%s" % (ep, token)
        body = urllib.parse.urlencode({"image": b64}).encode()
        try:
            d = http_json(url, data=body,
                          headers={"Content-Type": "application/x-www-form-urlencoded"},
                          timeout=60)
            if "words_result" in d:
                lines = [w["words"] for w in d["words_result"]]
                print("== OCR(%s) %d 行 ==" % (ep, len(lines)))
                print("\n".join(lines))
                return 0
            last_err = d
        except Exception as e:
            last_err = str(e)
    sys.exit("ERROR: OCR 失败: %s" % last_err)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("path", help="图片路径")
    ap.add_argument("--accurate", action="store_true", help="优先高精度版")
    a = ap.parse_args()
    if not os.path.exists(a.path):
        sys.exit("ERROR: 文件不存在: %s" % a.path)
    sys.exit(ocr(a.path, a.accurate))
