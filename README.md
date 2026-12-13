# FlashWiFi

> 轻量级的 Windows 网络加速工具箱 —— GitHub 智能加速 · DNS 改 IP · 全机网络优化 · 后台常驻 · 手机版油猴脚本

FlashWiFi 是一个纯 PowerShell 实现的开源加速工具，无需安装任何运行时。它不只是 GitHub 加速器：除了按三档策略智能加速 GitHub 访问，还支持一键更换系统 DNS（改 IP，内置十余家公共 DNS 与自定义输入）、记录并复用历史 IP 转发记录、对整机网络与 Git 做专项优化，并提供图形控制面板、后台自动监测，以及配套的**手机端油猴脚本**。

## ✨ 核心特性

### 🧠 三档智能加速（避免过度加速）

| 检测结论 | 策略 |
|---|---|
| 可直连且质量极佳（github.com TCP ≤ 100ms） | **不加速**（已有加速条目自动清除） |
| 可直连但网速不佳 | **页面加速**（仅核心域名，轻量介入） |
| 完全无法直连 | **深度加速**（覆盖 13 个 GitHub 专项域名） |

### 🌐 DNS 改 IP · v1.1 大幅扩充

内置十余家公共 DNS 预设，一键切换 / 一键恢复，也可手动输入任意 DNS：

| 预设 | 主 DNS | 特点 |
|---|---|---|
| Cloudflare | `1.1.1.1` | 速度快、隐私友好 |
| Google | `8.8.8.8` | 全球通用 |
| Quad9 | `9.9.9.9` | 恶意域名拦截 |
| AdGuard | `94.140.14.14` | 去广告 + 防恶意 |
| ControlD Family | `76.76.2.3` | 家庭内容过滤 |
| 阿里 AliDNS | `223.5.5.5` | 国内解析快 |
| 腾讯 DNSPod | `119.29.29.29` | 国内解析稳 |
| 114 DNS | `114.114.114.114` | 老牌国内公共 DNS |
| Hinet 中华电信 | `168.95.1.1` | 台湾地区优化 |
| Yandex | `77.88.8.3` | 无广告过滤 |
| OpenDNS FamilyShield | `208.67.222.123` | 成人内容过滤 |
| AUTO | — | 恢复 DHCP 自动获取 |

### 📇 IP 转发记录缓存（v1.1 新增）

每一次测速结果都会写入本地记录库（`%LOCALAPPDATA%\FlashWiFi\ipcache.json`，默认保留 7 天、每域名上限 12 条）。下一轮选线时，已知最快的 IP 会被优先复测——**越用越准、越用越快**，即使某家 DoH DNS 暂时不可达也能靠历史记录兜底。面板实时显示记录条数。

### 🎯 GitHub 专项优化（v1.1 新增）

- **域名覆盖扩充**：从 9 个增加到 13 个，新增 `github-releases.githubusercontent.com`、`release-assets.githubusercontent.com`、`media.githubusercontent.com`、`cloud.githubusercontent.com`、`camo.githubusercontent.com`、`ghcr.io`（容器镜像）
- **真实 HTTP 验证**：不止 TCP 建连，还会用 `curl --resolve` 强制走选定线路请求网页 / raw 文件 / codeload 源码包，回报 HTTP 状态码、耗时与**实测下载速度（KB/s）**
- **Git 客户端调优**：一键写入 `http.postBuffer`（大仓库推送不再失败）、`http.lowSpeedLimit/Time`（避免永久卡死）、`fetch.parallel`、`core.compression`，并把不安全的 `git://` 协议重定向到 HTTPS；原值自动备份，可随时还原

### 🖥 其他

- **图形控制面板** — 一键开关、实时状态卡、运行日志、托盘常驻
- **全程自动监测** — 后台每 N 分钟重测，线路劣化无感切换
- **全机网络优化** — TCP 自动调优 / DCTS / Fast Open / 初始 RTO / 任务卸载 / 禁止省电关网卡
- **安全可恢复** — 首次修改 hosts 自动备份，所有开关均可一键还原

## 🚀 快速开始（一键下载）

**Windows** — 在 PowerShell 中执行这一条命令，自动下载到桌面并打开控制面板：

```powershell
irm https://raw.githubusercontent.com/thepgl114514/FlashWiFi/main/install.ps1 | iex
```

手动获取：

```powershell
git clone https://github.com/thepgl114514/FlashWiFi.git
# 或: Code -> Download ZIP, 解压后双击 FlashWiFi.cmd
```

> 首次运行需要一次管理员授权（UAC 点「是」）——改 hosts、DNS 与网络参数都需要管理员权限，脚本会自动申请。

## 📱 手机版（油猴脚本）

在安卓手机上安装 **Tampermonkey / Violentmonkey**（可用 Kiwi Browser、Via、Firefox for Android 等支持扩展的浏览器），然后：

1. 浏览器打开安装页：<https://github.com/thepgl114514/FlashWiFi/raw/main/userscript/FlashWiFi-GitHub.user.js>
2. 管理器弹出安装界面 → 点「安装」
3. 打开 GitHub 网页版，右下角出现 **FW** 状态球，点一下即可开关加速
4. 扩展菜单里可切换镜像：`ghfast.top`、`gh-proxy.com`、`ghproxy.net`、`mirror.ghproxy.com`、`gh.llkk.cc`，或填写自定义前缀

脚本会重写 Release 附件、`raw.githubusercontent.com`、`codeload.github.com` 与 gist raw 的下载链接，让其经由镜像中转，显著改善手机端浏览器下载 GitHub 资源慢/断的问题。

> ⚠️ **安全提示**：第三方镜像会中转你的下载内容。请勿用它下载包含隐私或凭据的私有仓库；对安全性敏感的场合建议只使用「直连」或自建代理。镜像可用性随时间变化，可自行增删列表。

## 📖 使用说明

### 1. 打开控制面板

双击 `FlashWiFi.cmd`（或右键 `FlashWiFi.ps1` → 使用 PowerShell 运行）。

### 2. 一键启用 GitHub 加速

点击 **「一键启用加速」**：程序立即实测各域名最快线路并写入 hosts，同时拉起独立后台进程按设定间隔（默认 3 分钟）持续监测。若直连质量本就极佳，后台会自动清除加速条目，不做多余动作。点击 **「停止加速」** 退出后台并清除全部 hosts 条目。

档位可选 **智能自动 / 强制页面加速 / 强制深度加速**，监测间隔 1–60 分钟可调。

### 3. 立即检测 + GitHub 体检

点击 **「立即检测 + GitHub 体检」**：后台执行一次仅检测轮（不修改 hosts），完成后状态卡会显示三行 HTTP 验证结果与实测下载速度。

### 4. DNS 改 IP

下拉选择预设点 **「应用 DNS」**；或在「自定义」框输入（如 `1.1.1.1 8.8.8.8`）优先使用自定义值；点 **「恢复自动」** 还原。设置作用于当前所有活动物理网卡。

### 5. 系统优化

- **开启全机网络优化**：`netsh int tcp set global autotuninglevel=normal / dcts=enabled / fastopen=enabled / initialrto=2000`、`netsh int ip set global taskoffload=enabled`，并关闭活动网卡「允许计算机关闭此设备以节约电源」
- **开启 Git 专项调优**：写入上表 Git 全局配置（自动备份原值）
- 两者都有对应的 **「恢复系统默认」/「还原 Git 设置」** 按钮

### 6. 后台运行

关闭面板窗口自动缩入系统托盘，加速继续生效；双击托盘图标重新打开。需要彻底停止请点「停止加速」。

## 🗂 项目结构

```
FlashWiFi/
├── FlashWiFi.cmd                            # 双击启动入口
├── FlashWiFi.ps1                            # 控制面板 (WinForms + 托盘 + 守护调度)
├── src/core.ps1                             # 核心引擎 (探测/测速/IP记录/hosts/DNS/优化)
├── userscript/
│   └── FlashWiFi-GitHub.user.js             # 手机版油猴脚本 (镜像中转)
├── install.ps1                              # Windows 一键安装脚本
└── README.md
```

运行时数据统一存放于 `%LOCALAPPDATA%\FlashWiFi\`：

| 文件 | 作用 |
|---|---|
| `flashwifi.log` | 完整运行日志 |
| `state.xml` | 最近一次检测结果（供面板读取） |
| `settings.json` | 开关 / 档位 / 间隔 / 后台 PID |
| `ipcache.json` | IP 转发记录缓存 |
| `gittune.json` | Git 调优前的原值备份 |
| `hosts.bak` | 首次修改前的 hosts 原始备份 |

## ❓ FAQ

**Q: 原理是什么？为什么改 hosts 能加速？**
A: GitHub 域名在不同地区解析到的 IP 质量差异很大。FlashWiFi 通过多家公共 DoH DNS 收集候选 IP，实测每条线路到 443 端口的建连延迟，把最优 IP 写入 hosts 实现「就近选线」；v1.1 还会用真实 HTTP 请求复核，并用 IP 记录缓存加速后续选线。

**Q: 会不会影响其他软件？**
A: 加速仅注入 GitHub 相关域名的 hosts 条目，直连恢复极佳时自动清除。DNS 与网络优化属于全局设置，面板内均可一键还原。

**Q: 手机能用吗？**
A: Windows 控制面板仅适用于电脑；手机端请使用仓库自带的油猴脚本（见上文「📱 手机版」），它通过镜像中转下载链接实现加速，无需 root、无需改 hosts。

**Q: 如何卸载？**
A: 点「停止加速」清除 hosts 条目并停止后台进程 → 如需一并还原 DNS 点「恢复自动」、还原 Git 点「还原 Git 设置」 → 删除程序目录与 `%LOCALAPPDATA%\FlashWiFi`。

## ⚠️ 免责声明

本项目仅供学习与网络诊断参考。修改 hosts / DNS / 内核网络参数 / Git 全局配置属于系统级操作，请在使用前了解其影响；使用第三方镜像中转下载会将请求内容与目标 URL 暴露给镜像方。因使用本软件造成的任何网络异常、数据泄露或损失，作者不承担责任。

## 📄 License

[MIT](LICENSE) © 2026 thepgl114514
