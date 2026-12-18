#!/bin/bash
# ================================================================
# diy-part1.sh —— 拉取可选 LuCI 插件到 package/custom
# 运行目录：上游源码根目录；时机：feeds install 之后、加载 .config / defconfig 之前
#
# 由 workflow 的 plugins 输入注入 DIY_PLUGINS：
#   none   —— 不拉任何可选插件（默认）；仅 xxstyle 主题套件 + IPTV 依赖始终注入
#              （两者都放进已注册 feed + 手动建符号链接，不走 package/custom）
#   common —— kms(vlmcsd) + lumen 外部包（配合 plugins-common.config 编译 upnp/kms/samba/ttyd/wol/lumen）
#   all    —— 下表全部外部插件 + kms / lumen / ddns-go
#   也可直接填空格分隔的包名，例如 "luci-app-tailscale luci-app-openclash"
#
# ⚠ 关键：apk 仓库索引只扫描已注册 feed 的输出目录（base/luci/packages/...），
#   不扫 package/custom。凡是要装进固件的包必须放进某个 feed 目录并建
#   package/feeds/<feed>/<pkg> 符号链接，否则包会编译但进不了 packages.adb。
#   xxstyle（luci feed）与 IPTV 依赖（packages feed）都是这个模式。
# ⚠ 还需要把 CONFIG_PACKAGE_<包名>=y 写进 configs/*.config 才会真正编译。
# ⚠ 源码树/feeds 已有同名包时会跳过，避免 package index 出现重复包。
# ================================================================

set -u

MODE="${DIY_PLUGINS:-none}"
PKG_DIR="package/custom"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "=========================================="
echo "拉取可选插件 (diy-part1.sh): ${MODE}"
echo "=========================================="

clone() {
  local url="$1" dir="$2" br="$3"
  if [ -n "$br" ]; then
    git clone --depth 1 -b "$br" "$url" "$dir" >/dev/null 2>&1
  else
    git clone --depth 1 "$url" "$dir" >/dev/null 2>&1
  fi
}

# ---- ttyd 修复：libwebsockets 5.1.0 下启动后立即退出 ----
# 两套源码 feed 锁定的 packages 提交里 ttyd 仍是 1.7.7-r1，搭配 libwebsockets 5.1.0
# 时会打印 "Listening on port: 7681" 后立即退出（openwrt/packages#31418），
# LuCI 终端因此提示连接被拒绝。这里按上游修复补丁并提升 PKG_RELEASE；
# 若后续 feed 已自带修复则跳过。
TTYD_FIX_PATCH="$SCRIPT_DIR/scripts/ttyd/110-run-libuv-loop-directly.patch"
if [ -f "$TTYD_FIX_PATCH" ]; then
  for ttyd_dir in $(find feeds -maxdepth 4 -type d -name ttyd 2>/dev/null); do
    [ -f "$ttyd_dir/Makefile" ] || continue
    grep -q '^PKG_NAME:=ttyd$' "$ttyd_dir/Makefile" || continue
    if [ -f "$ttyd_dir/patches/110-run-libuv-loop-directly.patch" ]; then
      echo "跳过 ttyd 修复：feed 已自带补丁 ($ttyd_dir)"
      continue
    fi
    grep -q '^PKG_VERSION:=1\.7\.7$' "$ttyd_dir/Makefile" || continue
    grep -q '^PKG_RELEASE:=1$' "$ttyd_dir/Makefile" || continue
    mkdir -p "$ttyd_dir/patches"
    cp "$TTYD_FIX_PATCH" "$ttyd_dir/patches/110-run-libuv-loop-directly.patch"
    sed -i 's/^PKG_RELEASE:=1$/PKG_RELEASE:=2/' "$ttyd_dir/Makefile"
    echo "✅ ttyd 已打 libwebsockets 5.1 修复补丁 -> $ttyd_dir"
  done
fi

# ---- 别人 PT1570 固件同款插件（始终注入，与 plugins 模式无关）----
# 从外部仓库把包拷进 package/custom；源码树/feeds 已有同名包则跳过。
# 参数：$1=目标包名 $2=源路径(含 Makefile) —— 由下面的 wrapper 组装。
# 同时识别实体目录与 feeds install 建立的符号链接（-type l），
# 让 ImmortalWrt 源（packages feed 自带这两个包）干净跳过，不做多余 clone。
pkg_present() { find package -maxdepth 6 \( -type d -o -type l \) -name "$1" 2>/dev/null | grep -q .; }
copy_pkg() { # $1=源目录 $2=目标包名
  if pkg_present "$2"; then echo "跳过 $2：源码树已存在"; return 0; fi
  [ -f "$1/Makefile" ] || { echo "::warning::$2 无 Makefile，跳过"; return 0; }
  cp -r "$1" "$PKG_DIR/$2"
  echo "✅ $2 -> $PKG_DIR/$2"
}

# XxStyle 主题 4 件套（xxosdev/luci-theme-xxstyle v1.3.1，别人固件同款）
# 必须放进 luci feed 并建 package/feeds/luci/<pkg> 符号链接，让 apk 输出到
# bin/packages/<arch>/luci/（在 PACKAGE_SUBDIRS 索引扫描列表内）。
# ⚠ 不能放 package/custom：custom 不在索引列表，包会编译但装不进固件 ——
#   这正是本次"主题未生效"的根因（uci-defaults 把 mediaurlbase 指向
#   /luci-static/xxstyle，但固件里根本没有主题文件）。
# ⚠ 也不能用 ./scripts/feeds install：它读 feeds update 阶段的旧索引，
#   新拷入的包不在索引里会静默跳过，符号链接根本不建。
# 默认主题切换仍由 diy-part2.sh 的 97-luci-theme-default 负责。
XXSTYLE_PKGS="luci-theme-xxstyle luci-app-xxstyle xxstyle-data xxstyle-stun"
XX_FEED_DIR="feeds/luci/xxstyle-suite"
need_xxstyle=0
for p in $XXSTYLE_PKGS; do [ -f "package/feeds/luci/$p/Makefile" ] || need_xxstyle=1; done
if [ "$need_xxstyle" -eq 1 ]; then
  xxtmp="$(mktemp -d)/xxstyle"
  if clone "https://github.com/xxosdev/luci-theme-xxstyle" "$xxtmp" "main" && [ -d "$xxtmp/packages" ]; then
    mkdir -p "$XX_FEED_DIR" package/feeds/luci
    for p in $XXSTYLE_PKGS; do
      [ -f "$xxtmp/packages/$p/Makefile" ] || { echo "::warning::$p 无 Makefile，跳过"; continue; }
      # 清理旧缓存里 package/custom 的同名副本（之前错误注入遗留），避免同名包重复编译
      rm -rf "package/custom/$p"
      [ -d "$XX_FEED_DIR/$p" ] || cp -r "$xxtmp/packages/$p" "$XX_FEED_DIR/$p"
      ln -sfn "../../../$XX_FEED_DIR/$p" "package/feeds/luci/$p"
      echo "✅ $p -> $XX_FEED_DIR/$p (+ luci feed 符号链接)"
    done
  else
    echo "::warning::XxStyle 套件拉取失败，固件将不含 xxstyle 主题"
  fi
else
  echo "XxStyle 4 件套 luci feed 符号链接已齐全，跳过拉取"
fi

# ---- IPTV v2 依赖补齐（始终注入，三档都需要）----
# luci-app-rtl9617c-iptv-v2 在 common.config 始终层勾选，其依赖 msd_lite / rtp2httpd
# 只存在于 ImmortalWrt 的 packages feed；lyq1996 源锁定的是 OpenWrt 官方 packages
# （不含这两个包），defconfig 会静默丢弃缺失依赖，直到 apk install 才报
# "no such package" 使编译失败。
#
# 两次失败的教训（务必不要再退回旧写法）：
#   1) 放 package/custom —— 包能编译，但 apk 输出到 bin/packages/<arch>/custom/，
#      该目录不在 PACKAGE_SUBDIRS 扫描列表（只扫 base/luci/packages/...），
#      进不了 packages.adb。
#   2) 放 feeds/packages/net 再 ./scripts/feeds install —— install 读的是
#      feeds update 阶段生成的 feeds/packages.index；新拷入的包不在旧索引里，
#      install 只打印 "No feed for package" 并跳过，符号链接根本没建，
#      于是包既不编译、也不进 apk 索引。
#
# 正确做法：拷进 feeds/packages/net/ 后直接手动建立
# package/feeds/packages/<pkg> 符号链接（与 feeds install 产物完全一致）。
# 这样包归属 packages feed，apk 输出到 bin/packages/<arch>/packages/，
# 被 PACKAGE_SUBDIRS 扫描并收录进 packages.adb。
IPTV_SRC=""
for p in msd_lite rtp2httpd; do
  if [ -d "feeds/packages/net/$p" ] && [ -e "package/feeds/packages/$p" ]; then
    echo "跳过 $p：packages feed 目录与符号链接均已就绪"
    continue
  fi
  # 两个包都在同一个上游仓库，只需 clone 一次
  if [ -z "$IPTV_SRC" ]; then
    IPTV_SRC="$(mktemp -d)/packages"
    clone "https://github.com/immortalwrt/packages" "$IPTV_SRC" "master" \
      || echo "::warning::IPTV 依赖源拉取失败，固件将缺 msd_lite/rtp2httpd"
  fi
  src=""
  for cand in "$IPTV_SRC/net/$p" "$IPTV_SRC/packages/net/$p"; do
    [ -f "$cand/Makefile" ] && { src="$cand"; break; }
  done
  if [ -z "$src" ]; then
    echo "::warning::$p 源文件缺失，跳过（apk install 可能报 no such package）"
    continue
  fi
  mkdir -p feeds/packages/net package/feeds/packages
  [ -d "feeds/packages/net/$p" ] || cp -r "$src" "feeds/packages/net/$p"
  ln -sfn "../../../feeds/packages/net/$p" "package/feeds/packages/$p"
  if [ -f "package/feeds/packages/$p/Makefile" ]; then
    echo "✅ $p: feeds/packages/net + package 符号链接就绪"
  else
    echo "::error::$p 符号链接无效，IPTV 依赖将缺失"
  fi
done

# none：不拉任何可选外部包（xxstyle 主题套件 + IPTV 依赖始终注入，已在上面完成）
if [ "$MODE" = "none" ] || [ -z "$MODE" ]; then
  echo "none 模式：仅注入 xxstyle 主题套件 + IPTV 依赖，不拉任何可选插件"
  exit 0
fi

# ---- KMS（vlmcsd）—— common 与 all 模式注入 ----
# lyq 源的 openwrt feed 不带，从 immortalwrt 官方源补齐前后端。
case "$MODE" in
  common|all)
    if ! pkg_present luci-app-vlmcsd || ! pkg_present vlmcsd; then
      vltmp="$(mktemp -d)/vlmcsd"
      if clone "https://github.com/immortalwrt/luci" "$vltmp/luci" "master"; then
        copy_pkg "$vltmp/luci/applications/luci-app-vlmcsd" luci-app-vlmcsd
      fi
      if clone "https://github.com/immortalwrt/packages" "$vltmp/pkgs" "master"; then
        copy_pkg "$vltmp/pkgs/net/vlmcsd" vlmcsd
      fi
    fi
    ;;
esac

# ---- lumen（LED 屏/灯效控制）—— common 与 all 模式注入 ----
# 和 xxstyle 一样必须放进 luci feed + 手动建符号链接，不能放 package/custom，
# 否则包编译了却进不了 packages.adb、装不进固件。
case "$MODE" in
  common|all)
    if [ ! -f "package/feeds/luci/luci-app-lumen/Makefile" ]; then
      lmtmp="$(mktemp -d)/lumen"
      if clone "https://github.com/xxosdev/luci-app-lumen" "$lmtmp" "main" && [ -f "$lmtmp/Makefile" ]; then
        mkdir -p feeds/luci/extra package/feeds/luci
        rm -rf "package/custom/luci-app-lumen"   # 清理旧缓存错误注入的副本
        [ -d "feeds/luci/extra/luci-app-lumen" ] || cp -r "$lmtmp" "feeds/luci/extra/luci-app-lumen"
        ln -sfn "../../../feeds/luci/extra/luci-app-lumen" "package/feeds/luci/luci-app-lumen"
        echo "✅ luci-app-lumen -> feeds/luci/extra/luci-app-lumen (+ luci feed 符号链接)"
      else
        echo "::warning::luci-app-lumen 拉取失败，跳过"
      fi
    else
      echo "luci-app-lumen luci feed 符号链接已就绪，跳过"
    fi
    ;;
esac

# ---- ddns-go —— 仅 all 模式注入 ----
if [ "$MODE" = "all" ]; then
  # ddns-go（xxosdev 的 monorepo，含前端 luci-app-ddns-go + 后端 ddns-go；
  # lyq 源的 openwrt feed 不带，immortalwrt 源自带会跳过）
  if ! pkg_present luci-app-ddns-go || ! pkg_present ddns-go; then
    ddtmp="$(mktemp -d)/ddnsgo"
    if clone "https://github.com/xxosdev/luci-app-ddns-go" "$ddtmp" "main"; then
      copy_pkg "$ddtmp/luci-app-ddns-go" luci-app-ddns-go
      copy_pkg "$ddtmp/ddns-go" ddns-go
    else
      echo "::warning::ddns-go 拉取失败，跳过"
    fi
  fi
fi

# name|repo|branch|subdir(可空)
PLUGINS="
luci-app-openclash|https://github.com/vernesong/OpenClash|master|luci-app-openclash
luci-app-mosdns|https://github.com/sbwml/luci-app-mosdns|v5|luci-app-mosdns
luci-app-smartdns|https://github.com/pymumu/luci-app-smartdns|master|
luci-app-tailscale|https://github.com/asvow/luci-app-tailscale|main|
luci-app-openlist2|https://github.com/sbwml/luci-app-openlist2|main|luci-app-openlist2
luci-app-lucky|https://github.com/sirpdboy/luci-app-lucky|main|luci-app-lucky
luci-app-owq-wol|https://github.com/isalikai/luci-app-owq-wol|main|
luci-app-watchdog|https://github.com/sirpdboy/luci-app-watchdog|main|luci-app-watchdog
luci-app-taskplan|https://github.com/sirpdboy/luci-app-taskplan|main|luci-app-taskplan
luci-app-easytier|https://github.com/EasyTier/luci-app-easytier|main|luci-app-easytier
luci-app-nikki|https://github.com/nikkinikki-org/OpenWrt-nikki|main|luci-app-nikki
"

case "$MODE" in
  common)
    # common 层的 upnp/samba/ttyd/wol 均为上游 feed 自带，kms 已在上面注入，
    # 无需再从外部仓库拉包，这里留空。
    ENABLED="" ;;
  all)
    ENABLED=$(printf '%s\n' "$PLUGINS" | cut -d'|' -f1 | tr '\n' ' ') ;;
  *)
    # 自定义包名模式：拉用户显式指定的包
    ENABLED="$MODE" ;;
esac

mkdir -p "$PKG_DIR"

add_plugin() {
  local name="$1" url="$2" br="$3" sub="$4"

  if find package -maxdepth 5 -type d -name "$name" 2>/dev/null | grep -q .; then
    echo "跳过 $name：源码树已存在同名包"
    return 0
  fi

  local tmp src=""
  tmp="$(mktemp -d)/src"
  if ! clone "$url" "$tmp" "$br"; then
    echo "::warning::$name 拉取失败，跳过"
    return 0
  fi

  if [ -n "$sub" ] && [ -f "$tmp/$sub/Makefile" ]; then
    src="$tmp/$sub"
  elif [ -f "$tmp/$name/Makefile" ]; then
    src="$tmp/$name"
  elif [ -f "$tmp/Makefile" ]; then
    src="$tmp"
  fi

  if [ -z "$src" ]; then
    echo "::warning::$name 未找到 Makefile，跳过"
    return 0
  fi

  rm -rf "$PKG_DIR/$name"
  cp -r "$src" "$PKG_DIR/$name"
  echo "✅ $name -> $PKG_DIR/$name"
}

while IFS='|' read -r name url br sub; do
  [ -z "$name" ] && continue
  case " $ENABLED " in
    *" $name "*) add_plugin "$name" "$url" "$br" "$sub" ;;
  esac
done <<EOF
$PLUGINS
EOF

# lucky 编译链：前端 LUCI_DEPENDS:=+lucky，后端 lucky 同仓库同版本，需一并拷入
case " $ENABLED " in
  *" luci-app-lucky "*)
    tmp="$(mktemp -d)/lucky"
    if clone https://github.com/sirpdboy/luci-app-lucky "$tmp" main \
       && [ -f "$tmp/lucky/Makefile" ] \
       && ! find -L package -maxdepth 5 -type d -name lucky 2>/dev/null | grep -q .; then
      cp -r "$tmp/lucky" "$PKG_DIR/lucky"
      echo "✅ lucky 后端 -> $PKG_DIR/lucky"
    fi
    ;;
esac

# watchdog 是 monorepo：前端依赖 watchdog 本体，两个包都要拷
case " $ENABLED " in
  *" luci-app-watchdog "*)
    tmp="$(mktemp -d)/wd"
    if clone https://github.com/sirpdboy/luci-app-watchdog "$tmp" main \
       && [ -f "$tmp/watchdog/Makefile" ]; then
      rm -rf "$PKG_DIR/watchdog"
      cp -r "$tmp/watchdog" "$PKG_DIR/"
      echo "✅ watchdog 后端 -> $PKG_DIR/watchdog"
    fi
    ;;
esac

# nikki 是 monorepo：luci-app-nikki 依赖 nikki，nikki 依赖 mihomo 虚拟包
# 需把 nikki 核心与 mihomo-meta 一并拷进 package/custom（meta 版提供 mihomo）
case " $ENABLED " in
  *" luci-app-nikki "*)
    tmp="$(mktemp -d)/nikki"
    if clone https://github.com/nikkinikki-org/OpenWrt-nikki "$tmp" main; then
      for p in nikki mihomo-meta; do
        if [ -f "$tmp/$p/Makefile" ] && [ ! -d "$PKG_DIR/$p" ]; then
          cp -r "$tmp/$p" "$PKG_DIR/$p"
          echo "✅ $p -> $PKG_DIR/$p"
        elif [ -d "$PKG_DIR/$p" ]; then
          echo "跳过 $p：$PKG_DIR/$p 已存在"
        fi
      done
    else
      echo "::warning::nikki 依赖包拉取失败，luci-app-nikki 可能编译失败"
    fi
    ;;
esac

echo "diy-part1.sh 完成"
