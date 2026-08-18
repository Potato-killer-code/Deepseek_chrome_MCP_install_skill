#!/usr/bin/env python3
"""智能读图：OCR 优先，智谱视觉兜底。

策略（对所有会话生效）：
  1. 先跑百度 OCR 提取文字
  2. 文字 >= 阈值（默认 10 字）→ 直接输出 OCR 结果（识字准、快、便宜）
  3. 文字太少/没有 → 说明是图表/架构图/UI 截图等画面型内容
     → 调智谱 GLM-4V-Flash 描述画面含义

用法:
    python3 smart_read_image.py <图片路径>
    python3 smart_read_image.py <图片路径> --threshold 20   # 自定义阈值
    python3 smart_read_image.py <图片路径> --force-vision   # 强制走视觉

依赖: baidu_ocr.py（同目录）、智谱 API key（~/.hermes/config.yaml auxiliary.vision.api_key）
"""
import argparse
import base64
import json
import os
import re
import subprocess
import sys
import urllib.request

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)

DEFAULT_THRESHOLD = 10
VISION_PROMPT = (
    "请描述这张图片的内容。如果图里有图表、架构图、UI 界面，说明它们的结构和含义；"
    "如果只有少量文字，把文字原样读出来；如果没有文字，描述画面本身。用中文回答。"
)


def read_config_key(path, section, key):
    """从 config.yaml 里粗解析 auxiliary.vision.api_key（不依赖 yaml 库）。"""
    try:
        text = open(path, encoding="utf-8").read()
        # 定位 auxiliary: 段下的 vision: 段下的 key
        m = re.search(r"auxiliary:\s*\n(?:\s+.*\n)*?\s+vision:\s*\n((?:\s+.*\n)*?)(?=\S|\Z)", text)
        seg = m.group(1) if m else ""
        for line in seg.splitlines():
            if re.match(rf"\s+{re.escape(key)}:\s*['\"]?(.+?)['\"]?\s*$", line):
                return re.match(rf"\s+{re.escape(key)}:\s*['\"]?(.+?)['\"]?\s*$", line).group(1)
    except Exception:
        pass
    return None


def get_glm_key():
    env = os.environ.get("GLM_API_KEY") or os.environ.get("ZAI_API_KEY")
    if env:
        return env
    cfg = os.path.expanduser("~/.hermes/config.yaml")
    return read_config_key(cfg, "vision", "api_key")


def vision_describe(path):
    key = get_glm_key()
    if not key:
        return "ERROR: 找不到智谱 API key（GLM_API_KEY 或 config.yaml auxiliary.vision.api_key）"
    ext = os.path.splitext(path)[1].lower()
    mime = {"png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "webp": "image/webp"}.get(ext.lstrip("."), "image/png")
    b64 = base64.b64encode(open(path, "rb").read()).decode()
    body = {
        "model": "glm-4v-flash",
        "messages": [{
            "role": "user",
            "content": [
                {"type": "text", "text": VISION_PROMPT},
                {"type": "image_url", "image_url": {"url": f"data:{mime};base64,{b64}"}},
            ],
        }],
        "temperature": 0.2,
    }
    req = urllib.request.Request(
        "https://open.bigmodel.cn/api/paas/v4/chat/completions",
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {key}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            d = json.loads(resp.read().decode())
        return d["choices"][0]["message"]["content"]
    except Exception as e:
        return f"ERROR: 智谱调用失败: {e}"


def ocr_text(path, accurate=False):
    """调用 baidu_ocr.py，返回 (成功?, 文本)。"""
    args = [sys.executable, os.path.join(SCRIPT_DIR, "baidu_ocr.py"), path]
    if accurate:
        args.append("--accurate")
    r = subprocess.run(args, capture_output=True, text=True, timeout=90)
    if r.returncode != 0:
        return False, r.stderr.strip() or "OCR 失败"
    out = r.stdout.strip()
    lines = [ln for ln in out.splitlines() if ln and not ln.startswith("==")]
    return True, "\n".join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("path")
    ap.add_argument("--threshold", type=int, default=DEFAULT_THRESHOLD)
    ap.add_argument("--force-vision", action="store_true")
    a = ap.parse_args()
    if not os.path.exists(a.path):
        sys.exit("ERROR: 文件不存在: %s" % a.path)

    if not a.force_vision:
        ok, text = ocr_text(a.path)
        if ok:
            n = len(re.sub(r"\s", "", text))
            print(f"[OCR] 识别文字 {n} 字 (阈值 {a.threshold})")
            if n >= a.threshold:
                print(text)
                return
            print("文字太少，转视觉通道...\n")
        else:
            print(f"[OCR] 失败: {text}，转视觉通道...\n")

    print("[视觉] 智谱 GLM-4V-Flash:")
    print(vision_describe(a.path))


if __name__ == "__main__":
    main()
