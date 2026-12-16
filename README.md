# rtl9617c-openwrt-CI

Realtek RTL9617C 机型云编译仓库。本仓库只保存编译配置、补丁与 GitHub Actions 工作流；**编译时从云端拉取上游源码**，上游 OpenWrt 源码树结构保持不变。

- 可选上游源码（Run workflow 时选择）：
  - `lyq1996/rtl9617c-openwrt`，默认分支 `refactor`（OpenWrt）
  - `crysister/rtl9617c-immortalwrt`，默认分支 `master`（ImmortalWrt）
- 目标平台：`rtl9617c / generic`，内核 `6.18`
- 编译流程参考：<https://github.com/qwe-qaq/Actions-OpenWrt-AN758X/tree/main/.github/workflows>

## 支持机型

| 云编译选项 | Profile | 型号 | DTS |
| --- | --- | --- | --- |
| `tyfza1` | `tianyi_tyfza1_2p5g` | 天翼 TYFZA1 2.5G | `rtl9617c-tianyi-tyfza1-2p5g.dts` |
| `tyfca1-2p5g` | `tianyi_tyfca1_2p5g` | 天翼 TYFCA1 2.5G GPON ONT | `rtl9617c-tianyi-tyfca1-2p5g.dts` |
| `pt1500-h10` | `youhua_pt1500_h10_2p5g` | 优华 PT1500-H10 2.5G | `rtl9617c-pt1500-h10-2p5g.dts` |
| `pt1500-h01` | `youhua_pt1500_h01_2p5g` | 优华 PT1500-H01 2.5G | `rtl9617c-pt1500-h01-2p5g.dts` |
| `pt1570-h10-cu` | `youhua_pt1570_h10_cu_2p5g` | 优华 PT1570-H10-CU 2.5G | `rtl9617c-pt1570-h10-cu.dts` |
| `pt1570-h10-ct` | `youhua_pt1570_h10_ct_2p5g` | 优华 PT1570-H10-CT 2.5G | `rtl9617c-pt1570-h10-ct.dts` |
| `pt1570-r10` | `youhua_pt1570_r10_4ge` | 优华 PT1570-R10 4GE | `rtl9617c-pt1570-r10-4ge.dts` |
| `tyfza1-4ge` | `tianyi_tyfza1_4ge` | 天翼 TYFZA1 4GE | `rtl9617c-tianyi-tyfza1-4ge.dts` |
| `tyfza1-2p5g-asic` | `tianyi_tyfza1_2p5g_asic` | 天翼 TYFZA1 2.5G ASIC | `rtl9617c-tianyi-tyfza1-2p5g-asic.dts` |
| `tyfza1-4ge-asic` | `tianyi_tyfza1_4ge_asic` | 天翼 TYFZA1 4GE ASIC | `rtl9617c-tianyi-tyfza1-4ge-asic.dts` |

仅 4 个 TYFZA1 机型启用 FTTR 全光组网（`openwrt-fttr` + `luci-app-fttr`，来自上游 `rtl9617c` feed），其他机型不含。

## 仓库结构

```
.github/workflows/build.yml   # 云编译工作流
configs/common.config         # 通用配置（含可选插件开关示例）
configs/<profile>.config      # 每个机型的 Target Profile 配置
diy-part1.sh                  # 拉取可选插件到 package/custom
diy-part2.sh                  # 时区 / 主机名 / 固件版本 / LuCI 语言主题 / WiFi 首次开机启用
files/                        # 自定义覆盖层，prepare-config.sh 复制到源码根
  www/luci-static/resources/view/status/include/10_system.js
                              # LuCI 首页：PON 温度、CPU 频率与占用率（CPU 温度由 toys 挂件提供）
patches/                      # 额外补丁，路径与上游源码树一致
scripts/ttyd/                 # ttyd 1.7.7 + libwebsockets 5.1 修复补丁（diy-part1.sh 注入 feed）
scripts/build.sh              # 本地一键编译
scripts/prepare-config.sh     # 生成 .config + 应用补丁 + 复制 files/
scripts/defconfig.sh          # 唯一一次 defconfig，并校验目标/机型
```

## 修改配置

- 增加软件包：编辑 `configs/common.config` 或对应机型的 `configs/<profile>.config`。
- 新增机型：在上游 `target/linux/rtl9617c/image/Makefile` 确认 Profile 名，新建同名 `.config`，并在 `build.yml` 矩阵中加入一项。
- 补丁：按上游相对路径放到 `patches/`，例如 `patches/target/linux/rtl9617c/patches-6.18/`。

## DIY 定制

`diy-part1.sh` / `diy-part2.sh` ：

- `diy-part1.sh`：`plugins=common` 拉 passwall / smartdns / mosdns / taskplan / nikki / fluent；`all` 拉全部 13 个插件；也可填空格分隔的包名。拉取到 `package/custom/`，源码树已有同名包会跳过，拉取失败只告警不中断编译。 另外会为 feed 中的 `ttyd 1.7.7-r1` 自动补上 libwebsockets 5.1 启动即退出的修复补丁（对应上游 `openwrt/packages#31418`），否则 LuCI「终端」会显示连接被拒绝。
- **拉了包不等于会编译**：还要在 `configs/common.config` 里取消对应 `CONFIG_PACKAGE_xxx=y` 的注释。
- `diy-part2.sh`：默认时区 `CST-8 / Asia/Shanghai`（含升级保留配置的 uci-defaults）、**主机名按机型名生成**（`PROFILE` 去掉 4GE/2P5G/CU/CT/ASIC 后缀，如 `PT1570-H10`、`PT1500-H01`、`TYFZA1`）、LuCI 默认语言 zh_cn 与主题兜底（有 Argon 用 Argon，无 Argon 用 Fluent；保留配置升级后若旧主题已卸载会自动回退并清理残留主题项）、WiFi 首次开机默认启用（OpenWrt 源 `disabled` 补丁）、**固件版本只追加构建时间**（不带作者）。**5G WiFi 设置（国家码 / 信道 / 频宽）完全沿用上游源码默认值，不做覆盖。** 面板 LED、机身按钮（reset / rfkill / lights_toggle / WPS）与 WiFi 灯联动全部沿用上游 DTS、`rc.button` / `rc.wps` 和 `rtl9617c-pon-control` 的 `pon-leds.uc`，本仓库不再覆盖。
- **存储与网络共享**：7 个带 USB 的机型已启用 `block-mount` + `blockd`（热插拔自动挂载）以及 ext4 / vfat / exFAT / NTFS3 文件系统；`common.config` 启用 `luci-app-samba4`（自动带入 `samba4-server` 等依赖），所有机型可在 LuCI 使用「系统 → 挂载点」与「网络共享」。
- **上游新插件**：`common.config` 已启用 toys feed 的 `luci-app-rtl9617c-client-stats`（DHCP 租约页 IPv6/速率/流量列）与 packages feed 的 `luci-app-rtl9617c-multiwan`（v2.4.0-r2，统一多 WAN / 端口 VLAN 绑定 / 策略路由）。
- **⚠ nikki 与 multiwan 互斥**：两者都改 nftables 转发链，不能同时编译。默认 `plugins=none` 不拉 nikki 源码，此时 multiwan 生效；若要用 nikki（`plugins=common/all/luci-app-nikki`），`prepare-config.sh` 检测到 nikki 源码存在时会自动禁用 multiwan 并在日志里给出 `::warning::`。需要 multiwan 时把 `plugins` 设为 `none` 即可，无需手动改配置。
- **LuCI 首页温度 / 频率**：CPU 温度行由 toys feed 的 `luci-app-rtl9617c-status-temp` 挂件提供（已在 `common.config` 启用）；`files/` 覆盖层保留 PON 温度行（标签 `PON 温度`），型号直接取上游 DTS `model`、主机名取 UCI `hostname`，型号后追加 `(网口类别 , 频率 , CPU 占用)`，不再维护静态机型映射表。数据来自 `luci-app-rtl9617c-pon` 提供的 ubus 对象，前端源自 `xcc360/PT1570-R10-Actions`；不额外覆盖 ucode，避免影响「系统 → CPU 频率」调频面板。数据不可用时降级显示 `—`。
- 需要额外开机文件可在本仓库创建 `files/`，`prepare-config.sh` 会复制到上游源码根目录。
