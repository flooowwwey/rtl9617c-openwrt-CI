#!/usr/bin/env python3
"""恢复 PT1570 R10/H10-CU(CT) 与 TYFCA1 的 2.4G + 5G WiFi 面板灯（DT 驱动的 rtw89 AP LED）。

来源：https://github.com/xcc360/PT1570-R10-Actions（commit 22ad39b8a1）
原作者 xcc360，SPDX-License-Identifier: GPL-2.0-only。

根因：
  旧版 rtw89 补丁把 AP 固件的 WiFi LED 硬编码在模块 GPIO8 (active-low)，
  灯名 LED_WLAN_5G / LED_WLAN_2G。上游改成 DT 驱动后，rtw89_ap_led_register()
  只在 PCIe wifi 节点下存在 `leds` 子节点时注册灯。

兼容两类上游 DTS（2026-12-13 起上游原生加了 LED 节点，锚点也变了）：
  A) 新写法：&wifi5g { leds { led@8 { label="LED_WLAN_5G"; active-low; } } }
             &wifi2g { ... LED_WLAN_2G ... }        —— 节点已存在，通常缺 default-trigger
     定义写法 wifi5g: wifi@0,0 { ... } 同样支持。
  B) 旧写法：&pcie0_port { wifi@0,0 { ... } }        —— 5G
             &pcie1_port / &pcie2_port { wifi@0,0 { ... } }  —— 2.4G（TYFCA1 走 pcie2）
             无 leds 节点，整块插入。

幂等：灯节点 + reg=8 + active-low + trigger 齐全时跳过；节点在但缺 trigger 时补一行；
     有错误 trigger 值时改正。不重复插入节点。
用法：patch-wifi-led-gpios.py <src-root> <dts-rel-path>
"""
import pathlib
import re
import sys

# (wifi 节点名, 灯 label, default-trigger, 旧写法端口候选)
# phy0=2.4G / phy1=5G 由实机 iw dev 确认
LEDS = [
    ("wifi5g", "LED_WLAN_5G", "phy1radio", ["&pcie0_port"]),
    ("wifi2g", "LED_WLAN_2G", "phy0radio", ["&pcie1_port", "&pcie2_port"]),
]


def brace_pair(text: str, b: int) -> int:
    """给定 '{' 位置，返回配对 '}' 位置。"""
    depth = 0
    for j in range(b, len(text)):
        c = text[j]
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return j
    raise SystemExit("ERROR: unbalanced braces in DTS")


def find_node(text: str, alias: str, ports: list):
    """定位 wifi 节点，返回 (open_brace, close_brace)；找不到返回 None。"""
    # 新写法/节点定义：&wifi5g {  或  wifi5g: wifi@0,0 {
    for pat in (
        r"(?m)^[ \t]*&" + alias + r"[ \t]*\{",
        r"(?m)^[ \t]*" + alias + r"\s*:\s*wifi@0,0[ \t]*\{",
    ):
        m = re.search(pat, text)
        if m:
            b = text.find("{", m.start())
            return b, brace_pair(text, b)
    # 旧写法：&pcieX_port { ... wifi@0,0 { ... } }
    for port in ports:
        pm = re.search(r"(?m)^[ \t]*" + re.escape(port) + r"[ \t]*\{", text)
        if not pm:
            continue
        pb = text.find("{", pm.start())
        pc = brace_pair(text, pb)
        wm = re.search(r"wifi@0,0[ \t]*\{", text[pb + 1:pc])
        if wm:
            wb = pb + 1 + wm.end() - 1
            return wb, brace_pair(text, wb)
    return None


def node_indent(text: str, ob: int) -> str:
    """节点起始行的行首空白，用于推导子节点缩进。"""
    ls = text.rfind("\n", 0, ob) + 1
    return re.match(r"[ \t]*", text[ls:ob]).group(0)


def ensure_led(text: str, node, label: str, trigger: str) -> str:
    ob, cb = node
    ind = node_indent(text, ob) + "\t"

    lm = re.search(r"(?m)^([ \t]*)leds[ \t]*\{", text[ob + 1:cb])
    if lm:
        lb = ob + 1 + lm.end() - 1
        lc = brace_pair(text, lb)
        seg = text[lb:lc]
        if 'label = "%s"' % label in seg:
            tline = 'linux,default-trigger = "%s";' % trigger
            if tline in seg:
                print("  %s: present with trigger, skip" % label)
                return text
            # 已有其它 trigger 值 -> 改正
            old = re.search(r"(?m)^([ \t]*)linux,default-trigger[^\n]*", seg)
            if old:
                a, b = lb + old.start(), lb + old.end()
                print("  %s: fixed default-trigger -> %s" % (label, trigger))
                return text[:a] + old.group(1) + tline + text[b:]
            # label 行后补 trigger
            lab = re.search(r'label\s*=\s*"' + re.escape(label) + r'"\s*;', seg)
            pos = lb + lab.end()
            ls = text.rfind("\n", 0, pos) + 1
            line_ind = re.match(r"[ \t]*", text[ls:pos]).group(0)
            print("  %s: added default-trigger %s" % (label, trigger))
            return text[:pos] + "\n" + line_ind + tline + text[pos:]
        # leds 块存在但无该灯 -> 在块内追加 led@8
        led8 = (
            "%sled@8 {\n"
            "%s\treg = <8>;\n"
            '%s\tlabel = "%s";\n'
            "%s\tactive-low;\n"
            '%s\tlinux,default-trigger = "%s";\n'
            "%s};\n"
        ) % (ind + "\t", ind + "\t", ind + "\t", label,
             ind + "\t", ind + "\t", trigger, ind + "\t")
        print("  %s: added led@8 into existing leds block" % label)
        return text[:lb + 1] + "\n" + led8.rstrip("\n") + text[lb + 1:]

    # 无 leds 节点 -> 整块插入
    block = "\n".join(
        ind + ln if ln.strip() else ln
        for ln in (
            "leds {",
            "\t#address-cells = <1>;",
            "\t#size-cells = <0>;",
            "",
            "\tled@8 {",
            "\t\treg = <8>;",
            '\t\tlabel = "%s";' % label,
            "\t\tactive-low;",
            '\t\tlinux,default-trigger = "%s";' % trigger,
            "\t};",
            "};",
        )
    )
    print("  %s: inserted leds block (GPIO8 active-low -> %s)" % (label, trigger))
    return text[:ob + 1] + "\n" + block + text[ob + 1:]


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("usage: patch-wifi-led-gpios.py <src-root> <dts-rel-path>")
    rel = sys.argv[2]
    dts = pathlib.Path(sys.argv[1]) / rel
    if not dts.is_file():
        raise SystemExit("ERROR: DTS not found: %s" % dts)

    orig = dts.read_text(encoding="utf-8")
    text = orig
    for alias, label, trigger, ports in LEDS:
        node = find_node(text, alias, ports)
        if not node:
            print("  %s: wifi node not found, skip (机型可能无此 radio)" % label)
            continue
        text = ensure_led(text, node, label, trigger)

    if text != orig:
        dts.write_text(text, encoding="utf-8", newline="\n")
        print("  patched %s" % rel)
    else:
        print("  %s: no change" % rel)

    # 验证：出现过的灯必须带 reg=8 / active-low / 正确 trigger
    for _alias, label, trigger, _ports in LEDS:
        if 'label = "%s"' % label not in text:
            print("  WARN  %s not present (机型可能无此灯)" % label)
            continue
        m = re.search(r'label\s*=\s*"' + re.escape(label) + r'"\s*;', text)
        blk = text[max(0, m.start() - 200):m.start() + 400]
        if "reg = <8>" not in blk or "active-low" not in blk:
            raise SystemExit("ERROR: %s block lost reg=8 / active-low" % label)
        if 'linux,default-trigger = "%s"' % trigger not in blk:
            raise SystemExit("ERROR: %s missing default-trigger %s" % (label, trigger))
    print("  OK   WiFi LED DTS verified (GPIO8 active-low, phy0=2.4G / phy1=5G)")


if __name__ == "__main__":
    main()
