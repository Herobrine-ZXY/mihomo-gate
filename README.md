# mihomo-gate

Windows 上的**本地分流网关**：一个托盘 + 一个极简面板，底层是 [mihomo](https://github.com/MetaCubeX/mihomo) 的 TUN 模式。

装上之后，整台机器的流量按规则自动分流——国内直连、境外走代理，**任何程序都不需要单独设置**（包括不认系统代理的 Python / Node / CLI 工具）。

```
┌─ 面板（浏览器）        127.0.0.1:8090
├─ 托盘（通知区）        启停 / 切换 / 退出
├─ 控制服务（Python）    裁剪 API + 同源代理
└─ 内核（mihomo + TUN）  真正的分流在这里
```

## 为什么需要它

大多数"代理客户端"只做系统代理，而**系统代理只有浏览器认**。

```python
import requests
requests.get("https://api.example.com")   # ← 完全不看系统代理，直连出去失败
```

TUN 模式在网卡层接管，程序看到的就是一块正常的网卡，无从绕过。

## 特性

- **TUN 全局接管**：浏览器 / 桌面软件 / Python / Node / curl 一视同仁
- **fake-ip 分流**：靠"连接建立瞬间的域名"选路，不依赖 SNI 嗅探，对 ECH 免疫
- **订阅即插即用**：订阅作为 `proxy-provider` 动态加载，订阅更新不会覆盖你的规则
- **自动优选 / 手动固定**：`url-test` 组定时测速；`select` 组可随时钉死某个节点
- **零依赖托盘**：用 Windows 自带 .NET WinForms，不用 pip / npm 装任何东西
- **极简面板**：单文件 HTML，无框架、无 CDN、离线可用
- **开机静默自启**：两个计划任务分工，全程无窗口

## 目录结构

```
mihomo-gate/
├── core/                  # 内核（需自行下载，见下）
│   ├── mihomo.exe
│   └── wintun.dll
├── lite/index.html        # 控制面板（单文件）
├── config.example.yaml    # 配置模板
├── config.yaml            # 你的配置（git 忽略）
├── web_server.py          # 本地面板后端（Python 标准库）
├── tray.ps1               # 托盘程序（PowerShell + WinForms）
├── run_tun.cmd            # 内核启动入口（薄壳，转调 ps1）
├── run_tun.ps1            # 等网络就绪 → 启动 → 校验 TUN → 守护重试
├── boot.vbs               # 开机静默启动托盘
├── open.vbs               # 静默打开面板
├── dashboard.bat          # 起服务 + 开浏览器
├── install.ps1            # 注册任务 / 快捷方式
└── ico_gen.py             # 生成图标（无依赖）
```

## 依赖

| 需要 | 说明 |
|---|---|
| Windows 10 / 11 | TUN 依赖 wintun 驱动，仅 Windows |
| Python 3.8+ | 仅用标准库，**不需要 pip install** |
| mihomo | 官方 releases 下载，放到 `core/mihomo.exe` |
| wintun.dll | 放到 `core/wintun.dll`，TUN 网卡必需 |
| 一份订阅 | 任何 Clash / mihomo 兼容的订阅地址 |

### 下载内核

从 [mihomo releases](https://github.com/MetaCubeX/mihomo/releases) 取 `mihomo-windows-amd64-*.zip`，解压后把 exe 重命名为 `core/mihomo.exe`。

从 [wintun.net](https://www.wintun.net/) 下载 `wintun-0.14.1.zip`，取 `bin/amd64/wintun.dll` 放到 `core/`。

国内直连 GitHub 困难时可以用镜像前缀，例如 `https://gh-proxy.com/https://github.com/...`。

### 地理库（国内直连规则需要）

配置里用了 `GEOSITE,cn` 和 `GEOIP,CN`，需要两个数据文件放在**工作目录根**（不是 core）：

| 文件 | 来源 |
|---|---|
| `geosite.dat` | [meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat/releases) |
| `country.mmdb` | 同上 |

放到与 `config.yaml` 同级即可。文件缺失时 mihomo 会尝试自动下载，但国内通常下载失败会直接退出。

## 安装

1. 复制配置并填入订阅地址：

   ```powershell
   Copy-Item config.example.yaml config.yaml
   notepad config.yaml      # 把 <YOUR_SUBSCRIBE_URL> 换成你的订阅地址
   ```

2. 用**管理员身份**运行安装脚本：

   ```powershell
   powershell -ExecutionPolicy Bypass -File install.ps1
   ```

   它会注册两个计划任务并创建桌面快捷方式。

3. 启动内核：

   ```powershell
   schtasks /run /tn MihomoTun
   ```

4. 双击桌面 `mihomo-gate`，或在托盘图标上右键 →「打开面板」。

## 两个计划的职责

| 任务 | 触发 | 身份 | 作用 |
|---|---|---|---|
| `MihomoTun` | 开机 | **SYSTEM** | 启动内核、创建 TUN 网卡 |
| `MihomoUI` | 登录 | 当前用户 | 启动托盘 + 面板服务 |

拆成两个不是啰嗦——内核必须用 SYSTEM 跑，原因见下一条。

## 已知坑（都是实测踩出来的）

### 1. TUN 创建失败：`A required privilege is not held by the client`

wintun 建网卡需要 `SeLoadDriverPrivilege`。普通管理员令牌里这个权限是 **Disabled** 状态，mihomo 拿不到，报这个错。

**解法**：把内核注册成**开机触发的计划任务、以 SYSTEM 身份运行**。SYSTEM 令牌自带该权限。

### 2. `strict-route: true` 会自我死锁

开了它，mihomo **自己的** DNS 查询也会被塞回自己的 TUN。结果是：它要解析代理服务器的域名 → 解析请求进了自己 → 永远解析不出来。

**解法**：`strict-route: false`。

### 3. DNS 上游不要用被墙的 DoH

把 `fallback` 指向 `cloudflare-dns.com` 之类的后果是：解析超时 → 全部域名解析失败 → **整机断网**。

而且这完全没必要：已经是 fake-ip 模式了，客户端拿到的是假 IP，真实解析由代理端完成。**国内 UDP DNS 就够用。**

### 4. 延迟全是 `—` / 分组查不到节点

用了 `proxy-providers` 之后，节点详情**不在** `/proxies` 顶层，要从 `/providers/proxies/{name}` 取。只查前者会得到空列表。

### 5. 装了 GitHub / Steam 加速工具会打架

Watt Toolkit（Steam++）之类会把 `github.com` 等域名劫持到 `127.0.0.1`，还占用 `0.0.0.0:443`。它抢在代理前面把流量拐到本地，本地没人处理 TLS，必然失败。

**解法**：用这个工具时把加速器关掉。注意它可能不是改 hosts，而是在网络层拦截解析结果——所以清 hosts 也没用，必须退出进程。

### 6. IPv6 泄漏

机器有原生 IPv6 时，浏览器会优先走 IPv6 绕过隧道。本配置用 `dns.ipv6: false` 让 DNS 不返回 AAAA，客户端自然只走 IPv4（无泄漏，但也用不了 IPv6 资源）。需要 IPv6 的话自行放开 `dns.ipv6` 并确认 TUN 接管了 v6。

### 7. `.cmd` 文件里的中文路径

`cmd.exe` 按系统 ANSI 代码页解析批处理文件。脚本存成 UTF-8 又含中文路径时会静默失败（退出码 0、无任何日志）。

**解法**：本项目所有脚本都用相对路径（`%~dp0` / `$PSScriptRoot`），不含中文路径。自己改的时候注意这一点。

### 8. 开机触发时网络还没连上（最隐蔽的一个）

开机触发的计划任务**不等网络**。Wi-Fi 还没关联上时启动内核，会这样：

```
[TUN] default interface lost by monitor
Start TUN listening error: configure tun interface: set ipv4 address: Element not found.
```

可怕的地方在于**它不报错、也不退出**：进程活着、7890 和 9090 都在监听，看起来一切正常，但 TUN 根本没建起来，**所有流量都在直连**。测一下才发现 `api.anthropic.com` 返回的是 403 而不是 401。

**解法**：`run_tun.ps1` 在做三件事——

1. 先用 `Get-NetRoute 0.0.0.0/0` 轮询等默认路由出现（最多 180 秒）
2. 启动后 18 秒检查 `Mihomo` 网卡，没建成 → 杀掉重试（最多 3 次）
3. 建成后进入守护循环，每 30 秒检查，TUN 中途消失立刻重启

托盘也不再用"接口能通"当健康标准，而是**同时检查 TUN 网卡**，缺失时明确显示 `⚠ 内核在跑，但 TUN 未建立`。

## 面板接口

`web_server.py` 只监听 `127.0.0.1`：

| 方法 | 路径 | 作用 |
|---|---|---|
| GET | `/` | 控制面板（Zashboard） |
| GET | `/procs` | 进程分流 + 启停控制页 |
| GET | `/api/groups` | 精简后的节点与延迟 |
| GET | `/api/procs` | 进程白名单 + 运行中的进程 |
| POST | `/api/select?group=&name=` | 切换节点 |
| POST | `/api/start` | 启动内核 |
| POST | `/api/stop` | 停止内核 |
| POST | `/api/toggle` | 一键切换（在跑就停，停着就起） |
| POST | `/api/procs/add?name=` | 加入进程白名单 |
| POST | `/api/procs/remove?name=` | 移出进程白名单 |

设计上把 mihomo 约 500 KB 的 `/proxies` 响应裁到几 KB，浏览器每 3 秒拉一次也不心疼。

## 进程分流（只让指定程序走代理）

打开 <http://127.0.0.1:8081/procs>，或托盘菜单 →「进程分流 / 启停」。

左边是已加入的进程，右边是当前运行中的进程，点「加入 / 移出」即时生效。

它做的事：

1. 把选中的进程写进 `config.yaml` 里这段标记区块：

   ```yaml
   # ==== PROCESS-WHITELIST:BEGIN ====
     - PROCESS-NAME,chrome.exe,🚀节点选择
   # ==== PROCESS-WHITELIST:END ====
   ```

2. 调 `PUT /configs` 让内核热重载（**必须用绝对路径**，相对路径会返回 `Body invalid`）

前提是 `find-process-mode` 不能是 `off`，否则 `PROCESS-NAME` 规则根本不匹配——本项目用 `strict`，只在有进程规则时才查找进程，不拖性能。

验证规则是否真的命中，看内核日志：

```
[TCP] 198.18.0.1:7316(curl.exe) --> www.gstatic.com:443 match ProcessName(curl.exe) using 🚀节点选择[...]
```

> ⚠️ 每次改动都会重载配置，**已有连接会断开**——别在下载大文件或开会时改。

## 卸载

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall
```

会删除两个任务、桌面快捷方式并停止进程（程序文件保留，手动删目录即可）。

## 免责声明

本项目只是一层本地配置与界面封装，不提供、不代理、不销售任何网络服务。你需要自备合法合规的接入服务，并自行确认使用行为符合所在地法律法规与网络服务条款。

## License

MIT
