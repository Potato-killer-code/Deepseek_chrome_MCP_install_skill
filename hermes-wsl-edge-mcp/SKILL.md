---
name: wsl-edge-browser-mcp
description: "Drive the user's real logged-in Windows Edge/Chrome from WSL via chrome-devtools-mcp — bypasses Chromium 144+ security restrictions (8.3 short-path trick), loopback-only binding (netsh portproxy), and WSL NAT (firewall allow for WSL subnet). Use when the user asks the agent to open/read/interact with pages behind login walls (Feishu, dashboards, admin panels) from Hermes."
version: 1.0.0
author: Hermes Agent
license: MIT
platforms: [linux, macos, windows]
metadata:
  hermes:
    tags: [MCP, Browser, WSL, Edge, Chrome, CDP, Automation]
    related_skills: [native-mcp]
---

# WSL + Windows Edge Browser MCP（带登录态）

## When to Use

- 用户要求读取/操作需要登录的网页（飞书、知乎、后台管理面板……）
- 用户希望 AI 用他自己的浏览器会话做事（登录态、插件、cookie 全保留）
- Hermes 跑在 WSL，浏览器跑在 Windows，需要通过 CDP 桥接

## 架构

```
WSL: Hermes → mcp_servers.chrome (chrome-devtools-mcp via wrapper)
      → http://<WSL网关IP>:9222 → (Windows) netsh portproxy → 127.0.0.1:9222
      → Edge 151+ 用 8.3 短路径名启动的真实配置（登录态完整）
```

## 前置条件（首次设置）

1. Windows 装 Edge/Chrome；WSL 有 npx 和 python3
2. `pip install mcp --break-system-packages`（Hermes MCP 客户端依赖，缺了 MCP 静默禁用）
3. `~/.hermes/config.yaml` 增加：
   ```yaml
   mcp_servers:
     chrome:
       command: "/home/<user>/.hermes/scripts/chrome-mcp-wrapper.sh"
       args: []
       timeout: 180
       connect_timeout: 90
   ```
4. Windows 管理员一次（UAC）：
   ```
   netsh interface portproxy add v4tov4 listenport=9222 listenaddress=0.0.0.0 connectport=9222 connectaddress=127.0.0.1
   netsh advfirewall firewall add rule name=CDP9222-WSL dir=in action=allow protocol=TCP localport=9222 remoteip=172.23.192.0/20
   ```
5. 用 `start-debug-edge.bat`（或 ensure 脚本）启动调试版 Edge

## 日常使用流程

1. **先跑 ensure**：`~/.hermes/scripts/ensure-debug-edge.sh`
   - 端口通了 → 直接用
   - 没通 → 自动杀旧实例、带参数拉起 Edge、等端口就绪
2. 使用 `mcp_chrome_*` 工具（list_pages / new_page / navigate_page / click / fill / take_screenshot / evaluate_script / list_console_messages…）
3. 截图要"看"：`take_screenshot`（已配 `--screenshotFormat jpeg` 减小体积）→ 交给 `vision_analyze`。视觉通道已配智谱 GLM-4V-Flash（`auxiliary.vision`: provider=`zai`, model=`glm-4v-flash`, base_url=`https://open.bigmodel.cn/api/paas/v4`）。**DeepSeek 主模型不支持图片**，`auto` 会解析到 DeepSeek 报 400 `unknown variant image_url`，必须显式配 vision provider（`zai` 是 Hermes 对 Z.AI/智谱 的 provider 名）。
4. 图片文字密集时，百度 OCR 比视觉模型更准：`python3 ~/.hermes/scripts/baidu_ocr.py <图> [--accurate]`（密钥在 `~/.hermes/scripts/ocr_keys.json`，access_token 自动缓存）。

## 核心坑（全部实测踩过）

| 现象 | 原因 | 解法 |
|------|------|------|
| `--remote-debugging-port` 启动后端口没开 | Chromium 144+ 安全机制：真实默认配置目录启动时静默忽略调试参数 | 用 8.3 短路径名指向同一目录：`C:\Users\<user>\AppData\Local\MICROS~1\Edge\USERDA~1`（短名因机器而异，.bat 里用 FSO.ShortPath 动态取） |
| 端口开了但 WSL 连不上 | Edge 151 无视 `--remote-debugging-address`，强制绑 127.0.0.1；WSL2 NAT 下 WSL 的 127.0.0.1 是它自己 | netsh portproxy 0.0.0.0:9223 → 127.0.0.1:9222（**代理口必须 ≠ Edge 口**） |
| Edge 重启后调试口再也起不来 | portproxy 占着 0.0.0.0:9222，Windows 下 Edge 无法再绑定 127.0.0.1:9222（先绑定 0.0.0.0 的后绑定被拒） | 代理口换 9223，与 Edge 的 9222 错开 |
| Edge 命令行出现 `--user-data-dir= C:\...`（等号后有空格） | PowerShell 里 `'--user-data-dir=' + $short` 拼接被拆成两个参数 → Edge 回落默认配置 → 调试口被安全机制无视 | 启动参数用 bash 完整插值形式 `'--user-data-dir=${SHORT}'`，不要用 PS 字符串拼接 |
| 连上了但被防火墙拦 | Windows 防火墙拦 WSL 子网入站 | `remoteip=172.23.192.0/20` 放行（网关用 `ip route show default` 查，按 /20 换算） |
| Edge 显示"正在现有浏览器会话中打开"就退出 | 已有无调试口的 Edge 实例在跑，新实例把参数转交后被忽略 | `taskkill /F /IM msedge.exe /T` 杀干净再带参启动 |
| 新版 `/json/new?url` 返回空 | Chromium 106+ 改用 PUT | `curl -X PUT "http://<ip>:9222/json/new?<url>"` |
| 从 WSL 跑 cmd.exe 报 UNC 路径错 | cmd.exe 不支持 `\\wsl.localhost\...` 作为当前目录 | 直接执行 Windows exe（WSL interop）或改用 powershell.exe；别用 cmd.exe 包一层 |
| `tasklist /FI "IMAGENAME eq msedge.exe"` 查不到进程 | /FI 过滤器从 WSL 传参被吞 | 用 `powershell.exe Get-Process msedge` |
| `mklink /J` 从 WSL 建 junction 路径损坏 | WSL→cmd 参数翻译把 `C:\...` 弄成 `C:\C:\...` | 放弃 junction 方案，用短路径名 |

## 验证清单

- [ ] `curl http://<网关IP>:9222/json/version` 返回 Browser 版本
- [ ] python mcp client 连 wrapper 能列出 29 个工具（list_pages / take_screenshot 等）
- [ ] `list_pages` 能看到用户真实标签页（说明登录态生效）
- [ ] 重启 Hermes 后 `mcp_chrome_*` 工具出现在工具列表
- [ ] vision：截图 → vision_analyze 能描述页面内容（否则查 auxiliary.vision 配置）

## 相关文件

- `scripts/ensure-debug-edge.sh`：按需确保调试口在线
- `scripts/start-debug-edge.bat`：Windows 手动/开机自启启动器（自动解析短路径）
- `scripts/chrome-mcp-wrapper.sh`：MCP wrapper（动态解析网关 IP，防 WSL 重启后 IP 变化）
- `scripts/setup-mcp.sh`：一键安装
