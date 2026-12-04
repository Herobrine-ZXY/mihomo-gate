# 第三方组件声明 / Third-Party Notices

本项目的代码以 MIT 许可发布，但它**运行依赖**以下第三方组件。
GitHub Releases 中的 MSI 安装包已内置这些组件，其许可归属如下。

---

## 1. mihomo

- 用途：内置代理内核，负责 TUN 接管与规则分流
- 版本：v1.19.34（`core/mihomo.exe`）
- 许可：**MIT License**
- 版权：Copyright (c) 2018 Dreamacro / MetaCubeX
- 来源：https://github.com/MetaCubeX/mihomo

MIT 许可允许再分发，要求保留版权与许可声明。

---

## 2. Wintun

- 用途：Windows 上的 Layer 3 TUN 虚拟网卡驱动（`core/wintun.dll`）
- 版本：0.14.1
- 许可：**Wintun Prebuilt Binaries License**
  （注意：Wintun 的**源码**是 GPLv2，但 wintun.net 提供的**预编译签名 DLL** 使用另一套更宽松的许可，
  明确允许随第三方软件分发）
- 版权：Copyright © 2018-2020 WireGuard LLC
- 来源：https://www.wintun.net/

按该许可，本 DLL 仅通过其公开 API 使用，未修改、未反编译。

---

## 3. meta-rules-dat（地理与域名规则数据）

- 用途：`country.mmdb`、`geosite.dat`，供 `GEOIP,CN` / `GEOSITE,cn` 规则使用
- 许可：**GPL-3.0**
- 来源：https://github.com/MetaCubeX/meta-rules-dat
- 上游数据：GeoIP 数据源自 MaxMind GeoLite2，具体条款见上述仓库

这些是**未经修改的数据文件**，按 GPL-3.0 随附分发。完整源码与生成脚本见上游仓库。
如果你不希望引入 GPL-3.0 组件，可以删除这两个文件并从配置中移除 `GEOSITE` / `GEOIP` 规则。

---

## 4. Python 标准库

- 用途：`web_server.py` 仅使用 Python 标准库，无第三方 pip 依赖
- 许可：PSF License

---

## 5. Zashboard（仅在发行包中内置）

- 用途：完整版控制面板前端（`web/dist`）
- 版本：v3.30.0
- 许可：**MIT License**
- 来源：https://github.com/Zephyruso/zashboard

本项目的源码仓库**不包含**它的构建产物；只有发行包（Releases 里的 zip）内置了前端文件。
如果目录下没有 `web/dist`，`web_server.py` 会自动回退到内置的 `lite` 极简页。

---

## 关于 MIT 与 GPL 并存

本项目自身的代码是 MIT。上表中的 GPL-3.0 组件（规则数据）与 GPLv2 源码组件（Wintun）属于
**独立组件**，以聚合方式随附分发，不影响本项目代码的 MIT 授权。

Wintun 使用的是面向预编译二进制的独立许可，不是 GPLv2，因此不产生 GPL 传染性问题。
