# FlashWiFi

> 轻量级的 Windows 网络加速工具箱 —— GitHub 智能加速 · DNS 改 IP · 全机网络优化 · 后台常驻

FlashWiFi 是一个纯 PowerShell 实现的开源加速工具，无需安装任何运行时。它不只是 GitHub 加速器：除了按三档策略智能加速 GitHub 访问之外，还支持一键更换系统 DNS（改 IP）、对整机网络进行优化，并提供图形控制面板与后台自动监测。

## ✨ 核心特性

- **🎛 图形控制面板** — 一键开关加速，实时查看线路质量、当前档位与运行日志
- **🧠 三档智能加速** — 自动检测网络状况，按需加速，避免过度加速：

  | 检测结论 | 策略 |
  |---|---|
  | 可直连且质量极佳（TCP ≤ 100ms） | **不加速**（已有加速条目自动清除） |
  | 可直连但网速不佳 | **页面加速**（仅 github.com 等核心域名） |
  | 完全无法直连 | **深度加速**（覆盖全部 9 个 GitHub 相关域名） |

- **🔍 全程自动监测** — 后台每 N 分钟自动重测，线路劣化时无感切换最快线路
- **🌐 DNS 改 IP** — 内置 Cloudflare `1.1.1.1`、Google `8.8.8.8`、阿里 `223.5.5.5`、腾讯 DNSPod 等预设，一键切换 / 一键恢复自动获取
- **⚡ 全机网络优化** — 开启后调整 TCP 自动调优、DCTS、TCP Fast Open、初始 RTO、任务卸载，并禁止系统为省电关闭网卡
- **🖥 后台运行** — 关闭窗口即入系统托盘，加速监测进程独立常驻，不依赖界面
- **🛟 安全可恢复** — 首次修改 hosts 自动备份；停止加速时自动清除全部注入条目

## 🚀 快速开始（一键下载）

在 **PowerShell** 中执行下面这一条命令，即可自动下载到桌面并打开控制面板：

```powershell
irm https://raw.githubusercontent.com/thepgl114514/FlashWiFi/main/install.ps1 | iex
```

或者手动获取：

```powershell
# 方式二: git clone
git clone https://github.com/thepgl114514/FlashWiFi.git

# 方式三: 在仓库页面 Code -> Download ZIP, 解压后双击 FlashWiFi.cmd
```

> 运行时需要一次管理员授权（UAC 弹窗点「是」）——修改 hosts、DNS 与网络参数都需要管理员权限，脚本会自动申请。

## 📖 使用说明

### 1. 打开控制面板

双击 `FlashWiFi.cmd`（或右键 `FlashWiFi.ps1` → 使用 PowerShell 运行）。

### 2. 一键启用 GitHub 加速

点击 **「一键启用加速」**：

- 程序立即实测各域名的最快线路并写入 hosts；
- 同时拉起独立后台进程，按设定间隔（默认 3 分钟）持续监测；
- 若直连质量本就极佳，后台会自动清除加速条目，不做多余动作；
- 点击 **「停止加速」** 则退出后台并清除全部 hosts 条目。

档位可选 **智能自动 / 强制页面加速 / 强制深度加速**，监测间隔 1–60 分钟可调。

### 3. DNS 改 IP

在下拉框选择预设（如 `Cloudflare 1.1.1.1`），点击 **「应用 DNS」**，作用于当前所有活动的物理网卡；选择 `AUTO (恢复自动获取)` 可随时还原。

### 4. 全机网络优化

点击 **「开启全机优化」**，将执行：

```
netsh int tcp set global autotuninglevel=normal   # 确认接收窗口自动调优开启
netsh int tcp set global dcts=enabled             # 启用拥塞控制增强
netsh int tcp set global fastopen=enabled         # TCP Fast Open 减少握手
netsh int tcp set global initialrto=2000          # 降低初始重传超时
netsh int ip set global taskoffload=enabled       # 启用网络任务卸载
+ 关闭活动网卡的"允许计算机关闭此设备以节约电源"
```

点击 **「恢复系统默认」** 可回退以上参数。

### 5. 后台运行

关闭面板窗口时会自动缩入系统托盘（右下角），加速继续生效；双击托盘图标可重新打开面板。面板退出时后台守护进程仍按设置运行，需要彻底停止请点「停止加速」。

## 🗂 项目结构

```
FlashWiFi/
├── FlashWiFi.cmd      # 双击启动入口
├── FlashWiFi.ps1      # 控制面板 (WinForms UI + 托盘 + 守护调度)
├── src/
│   └── core.ps1       # 核心引擎 (探测/测速/hosts/DNS/优化)
├── install.ps1        # 一键下载与安装脚本
└── README.md
```

运行时数据统一存放于 `%LOCALAPPDATA%\FlashWiFi\`（日志 `flashwifi.log`、状态 `state.xml`、设置 `settings.json`、hosts 备份 `hosts.bak`）。

## ❓ FAQ

**Q: 原理是什么？为什么改 hosts 能加速？**
A: GitHub 域名在不同地区被解析到的 IP 质量差异很大。FlashWiFi 通过多家公共 DoH DNS 收集候选 IP，实测每条线路到 443 端口的建连延迟，把最优 IP 写入 hosts 实现「就近选线」。

**Q: 会不会影响其他软件？**
A: 加速仅注入 GitHub 相关域名的 hosts 条目；直连恢复极佳时会自动清除。DNS 与网络优化属于全局设置，面板内均可一键还原。

**Q: 如何卸载？**
A: 点击「停止加速」清除 hosts 条目并停止后台进程，然后删除程序目录和 `%LOCALAPPDATA%\FlashWiFi` 即可。hosts 首次修改前的原始备份在 `%LOCALAPPDATA%\FlashWiFi\hosts.bak`。

## ⚠️ 免责声明

本项目仅供学习与网络诊断参考。修改 hosts / DNS / 内核网络参数属于系统级操作，请在使用前了解其影响；因使用本软件造成的任何网络异常或损失，作者不承担责任。

## 📄 License

[MIT](LICENSE) © 2026 thepgl114514
