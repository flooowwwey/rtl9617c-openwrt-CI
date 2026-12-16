#!/usr/bin/env bash
# Compose .config for one profile, apply patches, then run defconfig once.
# Must be called AFTER feeds update/install.
set -euo pipefail

PROFILE="${1:?Usage: prepare-config.sh <profile>}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${BUILD_DIR:-$ROOT/openwrt}"
COMMON="$ROOT/configs/common.config"
DEVICE="$ROOT/configs/${PROFILE}.config"

[ -f "$COMMON" ] || { echo "缺少 $COMMON" >&2; exit 1; }
[ -f "$DEVICE" ] || { echo "缺少 $DEVICE" >&2; exit 1; }

cat "$COMMON" "$DEVICE" > "$SRC/.config"

# Keep exactly one device profile selected
sed -i '/^CONFIG_TARGET_rtl9617c_generic_DEVICE_.*=/d' "$SRC/.config"
echo "CONFIG_TARGET_rtl9617c_generic_DEVICE_${PROFILE}=y" >> "$SRC/.config"

# luci-app-nikki (tproxy 透明代理) 与 luci-app-rtl9617c-multiwan (策略路由) 都改
# nftables 转发链，不能同时编译。nikki 的源码由 diy-part1.sh 按 plugins 输入拉取：
# 只有 package/custom/luci-app-nikki 真实存在时才说明本次要编 nikki，此时自动禁用
# multiwan，避免仅凭 config 里残留的 =y 造成误判（plugins=none 时该 =y 本就不会生效）。
if grep -q '^CONFIG_PACKAGE_luci-app-nikki=y' "$SRC/.config" \
   && grep -q '^CONFIG_PACKAGE_luci-app-rtl9617c-multiwan=y' "$SRC/.config" \
   && [ -d "$SRC/package/custom/luci-app-nikki" ]; then
  sed -i 's|^CONFIG_PACKAGE_luci-app-rtl9617c-multiwan=y|# CONFIG_PACKAGE_luci-app-rtl9617c-multiwan is not set (auto-disabled: conflicts with luci-app-nikki)|' "$SRC/.config"
  echo "::warning::luci-app-nikki 与 luci-app-rtl9617c-multiwan 不能同时编译，已自动禁用 multiwan。若要使用 multiwan，请把 plugins 设为 none 并注释 common.config 里 nikki 的 =y。"
fi

# Extra patches: relative paths under patches/ mirror the upstream source tree
if [ -d "$ROOT/patches" ]; then
  while IFS= read -r -d '' patch; do
    rel="${patch#"$ROOT/patches/"}"
    mkdir -p "$SRC/$(dirname "$rel")"
    cp "$patch" "$SRC/$rel"
    echo "应用补丁文件: $rel"
  done < <(find "$ROOT/patches" -type f ! -name 'README.md' -print0)
fi

# Copy optional files/ overlay from this repo (if present)
if [ -d "$ROOT/files" ]; then
  mkdir -p "$SRC/files"
  cp -r "$ROOT/files/." "$SRC/files/"
  echo "已复制 files/ 覆盖层"
fi

# NOTE: defconfig is NOT run here. diy-part2.sh runs after this step,
# then scripts/defconfig.sh expands .config exactly once.
