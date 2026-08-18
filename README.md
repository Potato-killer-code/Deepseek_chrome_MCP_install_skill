# Hermes WSL + Edge Browser MCP（带登录态）

> 给你的 AI 助手一双"眼睛"和一双手——直接驱动你 Windows 上已登录的真实 Edge 浏览器。

English: Give your Hermes Agent (or any MCP client) control over your real, logged-in Edge browser from WSL. The AI can open pages behind login walls, click, fill forms, and take screenshots using **your** session — while still running on whatever model you choose (DeepSeek, etc.).

---

## 这是什么

在 WSL 里运行的 Hermes Agent 通过 [chrome-devtools-mcp](https://github.com/ChromeDevTools/chrome-devtools-mcp)（谷歌官方 MCP 服务）直接接管 Windows 上的真实 Edge 浏览器：

- 带着你的登录状态（飞书、知乎、后台管理……登录墙页面直接可读）
- 29 个 MCP 工具：打开/切换页面、点击、填表、滚动、执行 JS、截图、监听网络请求
- 眼睛：截图交给视觉模型（智谱 GLM-4V-Flash 免费版）"看见"页面；文字密集的图走百度 OCR 精确识字
- 模型无关：你的主模型用 DeepSeek 也行，浏览器操作照常
- 浏览器窗口照常给你用，AI 在后台"附身"

## 为什么要这个方案（背景）

Chromium 144+（Chrome/Edge 2025 年中以后）出于安全考虑做了两个改动，导致"AI 接管登录浏览器"这件事不再开箱即用：

1. **`--remote-debugging-port` 被无视**——当浏览器用真实默认配置目录启动时，调试参数被静默忽略（防会话劫持）。只有用**非默认配置目录**启动才生效。
2. **强制回环监听**——`--remote-debugging-address` 被忽略，调试口只绑 `127.0.0.1`，WSL 里的程序无法直接访问 Windows 的回环地址。

本仓库给出绕过这两个限制的完整方案（不复制配置、不丢登录态）：

| 限制 | 绕过方案 |
|------|----------|
| 调试参数被无视 | 用 **8.3 短路径名**（如 `MICROS~1\Edge\USERDA~1`）指向同一真实配置目录——路径字符串不同，绕过比对检查，登录态完整保留 |
| 强制回环监听 | `netsh portproxy` 把 `0.0.0.0:9222` 转发到 `127.0.0.1:9222` + 防火墙规则**只放行 WSL 子网**（`172.23.192.0/20`），局域网其他设备连不上 |

## 快速开始

### 环境要求

- Windows 10/11 + WSL2（Ubuntu 等）
- Windows 上装有 Edge（或 Chrome，改一个路径即可）
- WSL 里有 Node.js（`npx` 可用）和 Python 3

### 一键安装

```bash
git clone https://github.com/<your-name>/hermes-wsl-edge-mcp.git
cd hermes-wsl-edge-mcp
./scripts/setup-mcp.sh
```

脚本会自动：

1. 安装 `mcp` Python 包（Hermes 的 MCP 客户端依赖）
2. 把 MCP 配置写进 `~/.hermes/config.yaml`（`mcp_servers.chrome`）
3. 弹一次 UAC 授权，配置 `portproxy` + 防火墙规则（仅放行 WSL 子网）
4. 复制「启动调试版 Edge」到 Windows 启动文件夹（**开机自动带调试口启动**，无需手动双击）
5. 立即启动调试版 Edge

### 手动安装（不想跑脚本）

```bash
pip install mcp --break-system-packages

# 1. 配置 wrapper（自动解析 WSL 网关 IP，重启不失效）
mkdir -p ~/.hermes/scripts
cp scripts/chrome-mcp-wrapper.sh ~/.hermes/scripts/
chmod +x ~/.hermes/scripts/chrome-mcp-wrapper.sh

# 2. 把下面的内容追加到 ~/.hermes/config.yaml
# mcp_servers:
#   chrome:
#     command: "/home/<user>/.hermes/scripts/chrome-mcp-wrapper.sh"
#     args: []

# 3. 用管理员权限执行（Windows 侧，弹一次 UAC）
#    注意：代理口(9223)必须与 Edge 调试口(9222)不同——同端口会阻止 Edge 绑定 127.0.0.1
netsh interface portproxy add v4tov4 listenport=9223 listenaddress=0.0.0.0 connectport=9222 connectaddress=127.0.0.1
netsh advfirewall firewall add rule name=CDP9223-WSL dir=in action=allow protocol=TCP localport=9223 remoteip=172.23.192.0/20

# 4. 启动调试版 Edge（Windows 侧）
scripts/start-debug-edge.bat
```

> `remoteip=172.23.192.0/20` 是 WSL2 默认 NAT 子网。不同机器可能不同，用 `ip route show default` 在 WSL 里查自己的网关，按 `/20` 换算。

### 使用

```bash
# 确保调试口可用（Edge 没开就自动拉起；已开就直接通过）
~/.hermes/scripts/ensure-debug-edge.sh

# 重启 Hermes，之后直接说：
# "打开 https://xxx 看看" / "帮我在这个页面点一下登录" / "截图给我看"
```

## 目录结构

```
hermes-wsl-edge-mcp/
├── README.md                    # 本文件
├── SKILL.md                     # Hermes skill 格式的完整操作手册（含全部踩坑记录）
├── LICENSE
├── scripts/
│   ├── setup-mcp.sh             # 一键安装（pip、config、portproxy、防火墙、开机自启）
│   ├── ensure-debug-edge.sh     # 按需确保调试口在线（Edge 没开自动拉起）
│   ├── start-debug-edge.bat     # Windows 手动启动脚本（自动解析 8.3 短路径）
│   ├── chrome-mcp-wrapper.sh    # MCP wrapper：启动时自动解析 WSL 网关 IP
│   ├── baidu_ocr.py             # 百度 OCR 识字（密钥走环境变量或 ocr_keys.json，仓库不含 key）
│   └── smart_read_image.py      # 读图一条龙：OCR 优先(≥10字直接用)，文字太少→智谱视觉兜底
└── skills/
    └── smart-image-reading/     # 读图策略 skill（OCR识字 + 视觉看画面，双通道）
        └── SKILL.md
```

> 密钥安全：仓库内**不含任何 API key**。智谱 key 配在 Hermes 的 config.yaml（auxiliary.vision），百度 key 放 `~/.hermes/scripts/ocr_keys.json`（用户自己创建），脚本从环境变量或这两个位置读取。

## 原理图

```
┌─ WSL ──────────────────────────┐   ┌─ Windows ───────────────────────────┐
│ Hermes Agent (DeepSeek 等)      │   │ Edge (真实配置, 8.3短路径启动)        │
│   │ mcp_chrome_* 工具           │   │   └─ CDP 调试口 127.0.0.1:9222      │
│   ▼                            │   │        ▲                           │
│ chrome-devtools-mcp (npx)      │   │        │ portproxy                  │
│   │ --browserUrl               │   │  0.0.0.0:9223 ──转发──> 127.0.0.1:9222│
│   └── http://<网关IP>:9223 ────┼───┘        ▲                           │
└────────────────────────────────┘            │ 防火墙: 仅放行 172.23.192.0/20
```

## 常见问题

**Q: 为什么必须用特殊方式启动 Edge？**
Chromium 144+ 安全机制：真实配置目录 + 普通启动 → 调试参数被无视。必须用 8.3 短路径名指向同一目录启动（见上表）。所以提供了开机自启，你不用每次手动操作。

**Q: 调试版 Edge 和我日常用的 Edge 有区别吗？**
没有。同一个配置、同一份登录态、同一个窗口。唯一区别是启动参数里多了一个调试口。

**Q: 安全吗？**
调试口只放行 WSL 子网（`172.23.192.0/20`），局域网其他设备无法连接。介意的话用完后关掉 Edge 即可（端口随之关闭）。

**Q: 换机器/重装系统怎么办？**
跑一遍 `setup-mcp.sh` 即可。短路径名会自动解析（`start-debug-edge.bat` 里用 `Scripting.FileSystemObject.ShortPath` 动态获取，不写死）。

**Q: 我想用 Chrome 而不是 Edge？**
`ensure-debug-edge.sh` 和 `.bat` 支持 `chrome` 参数/环境变量，README 里对应路径换成 Chrome 的（`%LOCALAPPDATA%\Google\Chrome\User Data`）。

## License

MIT
