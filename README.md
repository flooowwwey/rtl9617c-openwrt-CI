# rtl9617c-openwrt-CI

Realtek RTL9617C 机型云编译仓库。本仓库只保存编译配置、补丁与 GitHub Actions 工作流；**编译时从云端拉取上游源码**，上游 OpenWrt 源码树结构保持不变。

- 可选上游源码（Run workflow 时选择）：
  - `lyq1996/rtl9617c-openwrt`，默认分支 `refactor`（OpenWrt）
  - `crysister/rtl9617c-immortalwrt`，默认分支 `master`（ImmortalWrt）
- 目标平台：`rtl9617c / generic`，内核 `6.18`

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
configs/common.config         # 始终层：基础包 + xxstyle 主题 + RTL9617C 专用包（所有模式共用）
configs/plugins-common.config # common 层：upnp / kms / samba / ttyd / wol / lumen
configs/plugins-all.config    # all 层：passwall2 / nikki / ddns-go / pbr / easytier / openclash 等
configs/<profile>.config      # 每个机型的 Target Profile 配置
diy-part1.sh                  # 按模式拉外部插件；xxstyle/IPTV 依赖进已注册 feed 并建符号链接（进 apk 索引）
diy-part2.sh                  # 时区 / 主机名 / 固件版本 / LuCI 语言主题 / WiFi 首次开机启用
files/                        # 自定义覆盖层，prepare-config.sh 复制到源码根
  www/luci-static/resources/view/status/include/10_system.js
                              # LuCI 首页：PON 温度、CPU 频率与占用率（CPU 温度由 toys 挂件提供）
patches/                      # 额外补丁，路径与上游源码树一致
scripts/ttyd/                 # ttyd 1.7.7 + libwebsockets 5.1 修复补丁（diy-part1.sh 注入 feed）
scripts/build.sh              # 本地一键编译
scripts/prepare-config.sh     # 生成 .config + 应用补丁 + 复制 files/
scripts/defconfig.sh          # 唯一一次 defconfig，并校验目标/机型
scripts/cache-stamps.sh       # 缓存恢复后刷新 stamp / 冻结 host 戳 / 工具链指纹（prepare / freeze / fingerprint / status）
scripts/cache-roll.jq         # 缓存族分组规则（rollover 只保留最新一代）
```

### 工具链缓存判定

- `tools/toolchain` 是否重编由「工具链指纹」决定，而非 commit 是否精确命中：编译后把构建输入（`Makefile`、`rules.mk`、`include/version.mk` 等 version/toolchain 文件）的 sha256 写入随缓存走的 `staging_dir/host/.toolchain-fingerprint`。前缀回退命中旧缓存时，只要指纹一致就保留 compile 戳、跳过重编；只有指纹变化（上游真改了工具链）才重编，并用当前 commit 精确 key 重新保存。
- 保留 `CACHE_EXACT` 仅作旧缓存（无指纹文件）的回退判断。`cache-keepalive.yml` 防 7 天回收，`cache-clean.yml` 做旧代轮换。

## 修改配置

- 增加软件包：始终编译的放 `configs/common.config`；只在某档插件模式编译的放 `configs/plugins-common.config` 或 `configs/plugins-all.config`；机型专属的放 `configs/<profile>.config`。
- 新增机型：在上游 `target/linux/rtl9617c/image/Makefile` 确认 Profile 名，新建同名 `.config`，并在 `build.yml` 矩阵中加入一项。
- 补丁：按上游相对路径放到 `patches/`，例如 `patches/target/linux/rtl9617c/patches-6.18/`。

## DIY 定制

`diy-part1.sh` / `diy-part2.sh` ：

### 插件档位（Run workflow 的 `plugins` 输入）

`plugins` 决定**拉包与编译**两件事，`prepare-config.sh` 按档位叠加 config，`diy-part1.sh` 按档位拉外部包：

| 档位 | 编译内容 | 外部拉包 |
|---|---|---|
| `none`（默认） | 始终层：基础包 + XxStyle 主题 4 件套 + filemanager / package-manager / IPTV + RTL9617C 专用包（pon / multiwan / qos-v2 / pe / client-stats 等） | 只拉 XxStyle 主题套件 + IPTV 依赖（msd_lite / rtp2httpd），不拉任何可选插件 |
| `common` | 始终层 **+ upnp / kms(vlmcsd) / samba / ttyd / wol / lumen** | 额外拉 kms(vlmcsd) 前后端（lyq 源缺）+ lumen（进 luci feed）；upnp/samba/ttyd/wol 均为上游 feed 自带，无需拉 |
| `all` | common 层 **+ passwall2 / nikki / openclash / easytier / ddns-go / pbr / mosdns / smartdns / tailscale / openlist2 / lucky / owq-wol / watchdog / taskplan** | 上表全部外部插件，拉取失败只告警不中断编译 |

- **XxStyle 主题始终注入**：三档都编译（`xxosdev/luci-theme-xxstyle` v1.3.1 + 仪表盘 / data / stun 4 件套），默认主题由 `diy-part2.sh` 切换；别人 PT1570 固件同款生态。`diy-part1.sh` 把这 4 个包放进 **luci feed**（`feeds/luci/xxstyle-suite/`）并手动建 `package/feeds/luci/<pkg>` 符号链接，使其 apk 进入 `packages.adb` 从而真正装进固件——**不能放 `package/custom/`**，否则包会编译但装不上，uci-defaults 把 mediaurlbase 指向 `/luci-static/xxstyle` 却无主题文件，表现为"主题未生效"。
- **PassWall2**：由 `build.yml` 的 feeds 步骤添加 `passwall_packages` + `passwall2` 两个 feed 提供（替代原 passwall v1），核心包 xray-core / sing-box / geoview 等自动带入；仅 `all` 档编译。
- **代理插件运行时二选一**：PassWall2 与 Nikki 都是透明代理，均会接管 nftables 转发/DNS，**同时编译进固件没问题，但运行时只启用其中一个**（别人 PT1570 固件只装了 PassWall2）。两者与 multiwan 都可共存（multiwan 默认 `proxy_compat=1`）。
- **标准 feed 插件**：upnp / samba / ttyd / wol / pbr 等由两套上游 luci feed 自带，defconfig 自动展开依赖；IPTV（`luci-app-rtl9617c-iptv-v2`）由 rtl9617c feed 的 submodule 自动带入。
- **外部插件统一注入已注册 feed**：`diy-part1.sh` 从外部仓库拉的所有包，一律拷进 feed 目录并手动建 `package/feeds/<feed>/<pkg>` 符号链接——**LuCI 前端**（xxstyle 4 件套、lumen、vlmcsd / ddns-go 前端、插件表 11 个 `luci-app-*`）进 `feeds/luci/`，**后端守护/依赖**（msd_lite、rtp2httpd、vlmcsd、ddns-go、lucky、watchdog、nikki、mihomo-meta）进 `feeds/packages/net/`。这样 apk 输出到 `bin/packages/<arch>/{luci,packages}/`，被 `PACKAGE_SUBDIRS` 扫描收录进 `packages.adb`，真正装进固件。**不再使用 `package/custom/`**（不在索引目录，包会编译但装不上）。
- **IPTV 依赖补齐（始终注入）**：`luci-app-rtl9617c-iptv-v2` 依赖 `msd_lite` / `rtp2httpd`，这两个包只在 ImmortalWrt 的 packages feed 里；lyq1996 源锁定 OpenWrt 官方 packages（不含它们），缺失会在 apk install 阶段报 `no such package` 中断编译。`diy-part1.sh` 始终从 `immortalwrt/packages` 把这两个包拷进 **`feeds/packages/net/`**，并**手动建立** `package/feeds/packages/<pkg>` 符号链接（已有则跳过），使其随 packages feed 输出到 `bin/packages/<arch>/packages/` 并进入 apk 仓库索引。⚠ 不能用 `./scripts/feeds install <pkg>`——它读的是 `feeds update` 阶段生成的旧 `feeds/packages.index`，新拷入的包不在索引里，install 会静默跳过、符号链接根本不建。也不能放 `package/custom/`（custom 不在索引目录列表，包会编译但进不了 `packages.adb`）。三档都注入。
- 也可给 `plugins` 填空格分隔的包名走自定义拉包（如 `luci-app-tailscale`），此时只拉包、编译项需自行加入对应 config 文件。
- `diy-part2.sh`：默认时区 `CST-8 / Asia/Shanghai`（含升级保留配置的 uci-defaults）、**主机名按机型名生成**（`PROFILE` 去掉 4GE/2P5G/CU/CT/ASIC 后缀，如 `PT1570-H10`、`PT1500-H01`、`TYFZA1`）、LuCI 默认语言 zh_cn、**默认主题 XxStyle**（旧的 Fluent 兜底已移除）等。
- 需要额外开机文件可在本仓库创建 `files/`，`prepare-config.sh` 会复制到上游源码根目录。
