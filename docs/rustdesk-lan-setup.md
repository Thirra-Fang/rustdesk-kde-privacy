# 局域网 RustDesk 直连 + 虚拟屏防窥联动指南

本文整理了在局域网环境中使用 **RustDesk IP 直连** 并搭配 `rustdesk-kde-privacy` 的推荐配置与操作习惯。

## 1. 被控端 RustDesk 直连配置

1. 在被控端（KDE Wayland 主机）安装并启动 RustDesk 系统服务：
   ```bash
   sudo systemctl enable --now rustdesk.service
   ```
2. 在 RustDesk 设置中：
   - 开启 **允许 IP 直接访问（Enable direct IP access）**（默认监听端口 `21118/tcp`）。
   - 设置 **永久密码（Permanent password）**（建议配合「仅使用永久密码」或强密码策略）。
3. 如果本机启用了防火墙（例如 `ufw` 或 `firewalld`），仅对受信任局域网放行 `21118/tcp`，**不要放行 `5910/tcp`**（`krfb-virtualmonitor` 内部端口）：
   ```bash
   # 示例：UFW 仅放行局域网网段访问 RustDesk 直连端口
   sudo ufw allow from 192.168.0.0/16 to any port 21118 proto tcp
   ```

## 2. 控制端连接方式

1. 在被控端查看当前局域网 IP：
   ```bash
   ip -4 -br a
   ```
2. 控制端安装 RustDesk 后，直接输入被控端局域网 IP（无需经过公共中继/ID 服务器），输入永久密码即可连接。

## 3. 推荐的防窥配合节奏

| 阶段 | 操作 | 说明 |
|------|------|------|
| 连接前 | 按 `Meta+Shift+P`（或运行 `rd-privacy-on`） | 先创建虚拟屏并隐藏物理面板，避免连接后再切换捕获源 |
| 开始远控 | 控制端直连被控端 IP | Wayland/Portal 直接捕获虚拟主屏，桌面图标正常显示 |
| 临时查看本机 | 按一次 `Meta+Shift+O`（`rd-privacy-off`） | 进入 `SOFT` 镜像模式，本机可看画面且远端不断流 |
| 重新隐藏本机 | 按 `Meta+Shift+P`（`rd-privacy-on`） | 复用已有虚拟屏，立即关闭物理面板显示 |
| 结束远控 | 先断开 RustDesk，再按第二次 `Meta+Shift+O`（或 `rd-privacy-off --full`） | 彻底销毁虚拟屏，回到纯物理屏模式 |

## 4. 常见问题

- **锁屏注意**：先开启防窥再锁屏可行；已锁屏状态下全局快捷键通常不会触发。如果回来时屏幕全黑，可远端解锁后软关闭，或按 `Ctrl+Alt+F3` 切到 TTY / 通过 SSH 执行 `rd-privacy-rescue`。
- **桌面图标空白**：若进入虚拟屏后远端桌面未显示图标，可在远端终端重新执行一次 `rd-privacy-on`（已开启时会重新绑定图标到 `screen 0`）或重连 RustDesk。
