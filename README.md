# rustdesk-kde-privacy

**中文** | [English](README_en.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Desktop: KDE Plasma 6 Wayland](https://img.shields.io/badge/Desktop-KDE%20Plasma%206%20Wayland-1d99f3.svg)](#环境要求)
[![Shell: Bash](https://img.shields.io/badge/Shell-Bash-4eaa25.svg)](#命令行工具参考)

面向 **Linux KDE Plasma 6 (Wayland)** 的 **RustDesk 虚拟屏防窥工具集**。通过创建 KWin 虚拟显示器接管桌面并禁用本机物理面板，在远控时让本机屏幕完全熄灭/黑屏，而远端控制端依然能够流畅查看与操作正常桌面。

---

## 为什么需要这个项目？

在 Linux Wayland 环境下使用 RustDesk 进行远程控制时，常见的防窥做法往往存在痛点：

| 方案 | 常见表现 / 局限 |
|------|----------------|
| RustDesk 自带 Privacy Mode | 在 Linux Wayland 下普遍不可用或行为不稳定 |
| `kscreen-doctor --dpms off` | 部分 Wayland 合成器 / Portal 在输出进入 DPMS 睡眠后会冻结远端推流 |
| 仅将亮度调至 0 | 不少屏幕最低亮度仍隐约可见，且容易被误触/系统策略唤醒 |
| **本项目（虚拟屏 + 软开关镜像）** | **KWin 虚拟屏接管主桌面，物理屏彻底禁用；临时本机看屏用镜像软关闭，不断开 RustDesk 连接** |

---

## 工作原理与状态机

本项目借助 KDE 官方工具 `krfb-virtualmonitor` 动态拉起一个与物理屏同分辨率/同缩放比的虚拟输出（默认 `Virtual-rdprivacy`），再通过 `kscreen-doctor` 控制虚拟屏与物理屏的启用、主屏优先级和镜像关系：

```mermaid
stateDiagram-v2
    [*] --> OFF
    OFF --> ON : rd-privacy-on / Meta+Shift+P\n创建虚拟屏 + 禁用物理屏
    ON --> SOFT : rd-privacy-off / Meta+Shift+O\n软关闭：物理屏镜像虚拟屏（不断流）
    SOFT --> ON : rd-privacy-on / Meta+Shift+P\n复用虚拟屏，仅隐藏物理屏
    SOFT --> OFF : 再次 rd-privacy-off / Meta+Shift+O\n彻底销毁虚拟屏，恢复单物理屏
    ON --> OFF : rd-privacy-off --full\n强制直接彻底关闭
    ON --> PARTIAL : 进程异常退出 / 重启残留
    SOFT --> PARTIAL : 进程异常退出 / 重启残留
    PARTIAL --> OFF : rd-privacy-rescue\nTTY / SSH 强制恢复物理屏
    ON --> OFF : rd-privacy-rescue
```

---

## 核心特性

- **真正隐藏物理面板**：直接通过 `kscreen-doctor` 禁用物理输出，旁人看不到任何桌面画面，远端经 Wayland/Portal 持续捕获虚拟屏。
- **双段式软开关（Soft Off）**：首次按关闭防窥时，仅将物理屏设为虚拟屏的镜像（`SOFT` 状态），捕获目标不变，远端 RustDesk 通常**无需重连**；再次按关闭防窥才销毁虚拟屏回到纯物理屏。
- **零配置自动探测**：自动识别主物理显示器名称（支持 `eDP-*`、`DP-*`、`HDMI-*` 等）、当前分辨率与 HiDPI 缩放比例，并兼容多语言 XDG 桌面目录。
- **桌面图标主屏重绑**：自动将 Plasma 桌面图标绑定到虚拟主屏（`screen 0`），解决切到虚拟屏后远端桌面图标空白的问题。
- **会话级随机密码**：`krfb-virtualmonitor` 每次启动自动生成 24 位随机临时密码（除非显式配置），降低本地监听端口的安全风险。
- **TTY / SSH 紧急救援**：提供 `rd-privacy-rescue`，即使本机黑屏也能切 TTY 或通过 SSH 一键恢复显示。
- **可脚本化状态查询**：`rd-privacy-status` 提供明确的退出码（`0=ON` / `1=OFF` / `2=PARTIAL` / `3=SOFT`），方便集成到状态栏、Waybar 或自定义 Plasma 部件。

---

## 环境要求

- **桌面环境**：KDE Plasma 6（Wayland 会话）
- **必需依赖**：
  - `krfb`（提供 `krfb-virtualmonitor`）
  - `libkscreen` / `kscreen`（提供 `kscreen-doctor`）
  - `bash`、`python3`
- **可选依赖**（缺失时自动优雅降级）：
  - `libnotify`（提供 `notify-send` 桌面通知）
  - `kconfig`（提供 `kwriteconfig6`，用于桌面图标重绑）
  - `xdg-user-dirs`（提供 `xdg-user-dir`）
  - `kservice`（提供 `kbuildsycoca6`，用于刷新 KDE 快捷方式缓存）

### 主流发行版依赖安装

```bash
# Arch Linux / CachyOS / EndeavourOS
sudo pacman -S krfb libkscreen python libnotify

# Fedora KDE
sudo dnf install krfb kscreen python3 libnotify

# Debian / Ubuntu / Kubuntu (Plasma 6)
sudo apt install krfb kscreen python3 libnotify-bin

# openSUSE Tumbleweed / Slowroll
sudo zypper install krfb kscreen6 python3 libnotify-tools
```

---

## 快速安装

```bash
git clone https://github.com/ThirraFang/rustdesk-kde-privacy.git
cd rustdesk-kde-privacy

# （可选）先检查运行依赖是否齐全
./install.sh --check-only

# 安装脚本到 ~/.local/bin，并注册 KDE 应用入口与全局快捷键
./install.sh
```

> [!TIP]
> 如果你打算本地修改仓库脚本并实时生效，可使用软链接模式安装：
> ```bash
> ./install.sh --symlink
> ```

### 安装脚本常用选项

| 参数 | 说明 |
|------|------|
| `--bindir DIR` | 指定脚本安装目录（默认 `~/.local/bin`） |
| `--appdir DIR` | 指定 `.desktop` 安装目录（默认 `~/.local/share/applications`） |
| `--symlink` | 以符号链接而非复制方式安装脚本 |
| `--no-desktop` | 仅安装命令行脚本，不安装 `.desktop` 快捷方式 |
| `--shortcut-on KEY` | 自定义开启防窥默认快捷键（默认 `Meta+Shift+P`） |
| `--shortcut-off KEY` | 自定义关闭防窥默认快捷键（默认 `Meta+Shift+O`） |
| `--check-only` | 仅检查依赖，不修改任何文件 |

安装后可在 **KDE 系统设置 → 快捷键** 中看到 **RustDesk 防窥开**（`Meta+Shift+P`）与 **RustDesk 防窥关**（`Meta+Shift+O`），也可随时按习惯重新绑定。

---

## 日常使用指南

### 快捷操作对照表

| 动作 | 默认快捷键 | 命令 | 效果 | 远端是否需重连 |
|------|------------|------|------|----------------|
| 开启防窥（首次） | `Meta+Shift+P` | `rd-privacy-on` | 创建虚拟屏并禁用物理屏 | 若已在连接中，可能需重连一次 |
| 开启防窥（已有虚拟屏） | `Meta+Shift+P` | `rd-privacy-on` | 复用虚拟屏，仅隐藏物理屏 | 通常不需要 |
| 软关闭防窥 | `Meta+Shift+O` | `rd-privacy-off` | 物理屏镜像虚拟屏（本机可见） | 通常不需要 |
| 彻底关闭防窥 | 再按一次 `Meta+Shift+O` | `rd-privacy-off` 或 `rd-privacy-off --full` | 销毁虚拟屏，回到纯物理屏 | 可能需要 |
| 查看当前状态 | — | `rd-privacy-status` | 输出 `ON` / `SOFT` / `OFF` / `PARTIAL` | — |
| 紧急救援恢复 | — | `rd-privacy-rescue` | 强制恢复物理屏并清理残留进程 | 可能需要 |

### 推荐操作流程

1. **连接前**：先按 `Meta+Shift+P` 开启防窥，再从另一端连接 RustDesk（Portal 会直接绑定虚拟屏，免去重连）。
2. **中途需要查看本机屏幕**：按一次 `Meta+Shift+O` 进入 `SOFT` 镜像状态；看完后再按 `Meta+Shift+P` 秒切回防窥，全程远端不断流。
3. **远控全部结束**：先断开 RustDesk，再连续关闭（处于 `SOFT` 时按一次 `Meta+Shift+O`，或执行 `rd-privacy-off --full`）彻底销毁虚拟屏。

> 如果需要搭配「局域网 RustDesk 直连」，请参考补充文档：[docs/rustdesk-lan-setup.md](docs/rustdesk-lan-setup.md)。

---

## 命令行工具参考

所有命令均支持 `-h` / `--help` 与 `-V` / `--version`。

- **`rd-privacy-on`**
  - `-p, --physical OUTPUT`：指定物理屏输出名（如 `eDP-1`、`DP-1`）
  - `-r, --resolution WxH`：手动指定虚拟屏分辨率（如 `1920x1080`）
  - `-s, --scale FACTOR`：手动指定 HiDPI 缩放比例（如 `1.5`）
- **`rd-privacy-off`**
  - `-f, --full`：跳过软关闭，立即彻底销毁虚拟屏（等价于 `RD_PRIVACY_FULL=1`）
  - `--soft`：若虚拟屏存在则强制保持/切换为软关闭镜像模式
- **`rd-privacy-status`**
  - 退出码约定：`0` = `ON`，`1` = `OFF`，`2` = `PARTIAL`（状态不一致），`3` = `SOFT`
- **`rd-privacy-rescue`**
  - `-p, --physical OUTPUT`：手动指定要强制恢复的物理屏

---

## 自定义配置与环境变量

可复制示例配置到用户配置目录按需定制：

```bash
mkdir -p ~/.config/rd-privacy
cp config.example ~/.config/rd-privacy/config
```

配置优先级：**命令行参数 > 环境变量 > `~/.config/rd-privacy/config` > 自动探测默认值**。

| 变量名 | 默认值 | 说明 |
|--------|--------|------|
| `RD_PRIVACY_PHYSICAL` | 自动探测 | 物理显示器输出名（可通过 `kscreen-doctor -o` 查看） |
| `RD_PRIVACY_RESOLUTION` | 匹配物理屏 | 虚拟屏分辨率（`WxH`） |
| `RD_PRIVACY_SCALE` | 匹配物理屏 | 虚拟屏缩放倍数（如 `1`、`1.25`、`1.75`、`2`） |
| `RD_PRIVACY_VIRT_NAME` | `rdprivacy` | 虚拟输出后缀（KWin 输出名为 `Virtual-<name>`） |
| `RD_PRIVACY_PORT` | `5910` | `krfb-virtualmonitor` 本地监听端口 |
| `RD_PRIVACY_VNC_PASSWORD` | 每次随机生成 | `krfb-virtualmonitor` 密码（留空最安全） |
| `RD_PRIVACY_RESTART_PLASMA` | `ON/关闭=1`，`软关闭=0` | 重绑桌面图标后是否重启 `plasmashell`（设为 `0` 可禁用重启） |
| `RD_PRIVACY_NOTIFY` | `1` | 是否发送桌面通知（`0` 为静默） |
| `RD_PRIVACY_LANG` | `auto` | 通知与提示语言：`auto` / `zh` / `en` |

---

## 安全提示与已知限制

> [!WARNING]
> **关于 `krfb-virtualmonitor` 与本地端口 `5910`**：
> 本项目仅借用 `krfb-virtualmonitor` 创建 KWin 虚拟输出，但该工具本身仍会在 `RD_PRIVACY_PORT`（默认 `5910/tcp`）上开启 VNC 监听，且仅支持通过命令行参数传入 `--password`（同一主机的本地进程可通过 `ps` 看到参数）。
> 1. 本项目默认每次启动自动生成随机强密码，**切勿**在不受信任网络中放行 `5910/tcp` 防火墙入站。
> 2. 建议确认本机防火墙（`ufw` / `firewalld` / `nftables`）默认拒绝 `5910/tcp` 入站连接。

- **锁屏限制**：先开防窥再锁屏通常可行；但**已锁屏状态**下 KDE 全局快捷键一般不会生效。如果锁屏回来发现面板黑屏，可通过远端解锁后执行软关闭，或在 TTY 中运行 `rd-privacy-rescue`。
- **多显示器环境**：当前脚本默认只禁用一个主物理显示器。如果你外接了多块显示器，请在 `~/.config/rd-privacy/config` 中显式指定 `RD_PRIVACY_PHYSICAL` 或按需扩展脚本。
- **首次开防窥远端画面不动**：若在 RustDesk 已连接后才首次创建虚拟屏，xdg-desktop-portal 可能仍绑定在旧物理屏上；断开并重连一次 RustDesk 即可。

---

## 故障排查与黑屏救援

### 本机黑屏且快捷键无响应怎么办？

1. 按 `Ctrl+Alt+F3` 切换到文本控制台（TTY），登录你的普通用户（或从另一台设备 SSH 登录本机）。
2. 执行救援命令：
   ```bash
   rd-privacy-rescue
   ```
3. 按 `Ctrl+Alt+F1` 或 `Ctrl+Alt+F2` 切回图形桌面，本机物理面板即恢复正常。

### 其他排查建议

- 查看虚拟屏进程日志：`cat ~/.config/rd-privacy/virtualmonitor.log`
- 查看当前详细状态：`rd-privacy-status`
- 如果远端桌面看不到桌面图标：再次执行一次 `rd-privacy-on`（会重新绑定桌面图标到 `screen 0`）或重连 RustDesk。

---

## 卸载

```bash
cd rustdesk-kde-privacy

# 移除已安装的脚本与 .desktop 文件（若防窥正在运行会自动先安全恢复物理屏）
./uninstall.sh

# 如需同时删除 ~/.config/rd-privacy 下的配置与状态文件
./uninstall.sh --purge-config
```

---

## 开发与测试

项目自带不依赖真实显示器的本地 Mock 测试套件（完整模拟 `kscreen-doctor`、`krfb-virtualmonitor`、`kwriteconfig6` 等工具），可直接安全运行：

```bash
./tests/test_rd_privacy.sh
```

---

## 许可证

基于 [MIT License](LICENSE) 开源。
