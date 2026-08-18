---
name: smart-image-reading
description: "读图策略（所有会话强制遵守）：OCR优先、视觉兜底。任何图片/截图（用户附件、浏览器截图、验证码、图表）先跑百度OCR提取文字，文字≥10字直接用OCR结果；无字或文字太少→用vision_analyze（智谱GLM-4V-Flash）描述画面。识字靠OCR（准/快/便宜），看画面靠视觉模型。"
version: 1.0.0
author: Hermes Agent
license: MIT
platforms: [linux, macos, windows]
metadata:
  hermes:
    tags: [vision, OCR, image, screenshot, GLM, Baidu]
    related_skills: [wsl-edge-browser-mcp]
---

# 读图策略：OCR 优先，视觉兜底

## When to Use

任何需要"读图"的场景：
- 用户发来图片/截图附件
- 浏览器截图（配合 wsl-edge-browser-mcp）
- 需要提取图中文字、理解图中内容的任何任务

## 核心规则（铁律）

1. **先跑百度 OCR**：`python3 ~/.hermes/scripts/baidu_ocr.py <图> [--accurate]`
2. **文字 ≥ 10 字** → 直接用 OCR 结果（识字准、快、免费额度内零成本）
3. **文字 < 10 字或 OCR 失败** → 说明是图表/架构图/UI/照片等画面型内容 → 调 `vision_analyze`（智谱 GLM-4V-Flash）描述画面
4. 一条龙脚本：`python3 ~/.hermes/scripts/smart_read_image.py <图> [--threshold N] [--force-vision]`（自动执行 1-3）

## 为什么这么分

| | 百度 OCR | 智谱 GLM-4V-Flash |
|---|---|---|
| 速度 | 0.3~1.5s | 2~5s（逐 token 生成） |
| 文字准确率 | 高（实测 57 行全对） | 中（密集小字会读偏/漏） |
| 擅长 | 纯识字 | 理解布局/图表/UI/语义 |

OCR 管识字，视觉管看画面——两双眼睛各管一摊。

## 脚本与密钥

- OCR 脚本：`~/.hermes/scripts/baidu_ocr.py`（密钥在 `~/.hermes/scripts/ocr_keys.json`，access_token 自动缓存 29 天）
- 视觉通道：Hermes `vision_analyze` 工具走 `auxiliary.vision`（provider=zai, model=glm-4v-flash, base_url=open.bigmodel.cn/api/paas/v4）
- 智谱 API key 在 `~/.hermes/config.yaml auxiliary.vision.api_key`（smart_read_image.py 自动读取）

## 验证清单

- [ ] OCR 通道：文字截图 → 输出纯文本 ≥ 阈值
- [ ] 视觉通道：`--force-vision` 或文字太少 → 智谱描述画面
- [ ] OCR 失败（如纯图片无字）→ 自动落到视觉，不报错中断
