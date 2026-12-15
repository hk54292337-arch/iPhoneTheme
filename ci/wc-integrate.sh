#!/usr/bin/env bash
# 微信界面风格开关集成：在 Facet 源码根目录（含 project.yml / Sources）执行。
# 通道：hotd0g（默认新通道）/ worse_query（兼容通道），运行时可切换，失败自动回退。
set -euo pipefail

WC_SHA="b5674e015d2f13eba36f4f6632e4f9fef0b7b99e"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENDOR_SRC="${WC_VENDOR_DIR:-$SCRIPT_DIR/wc}"

if [ ! -f project.yml ] || [ ! -d Sources ]; then
  echo "[wc] must run inside Facet source root (project.yml / Sources missing)" >&2
  exit 1
fi
if [ ! -f Sources/Access/worse_query.h ]; then
  echo "[wc] Sources/Access/worse_query.h missing; run GestaltX fetch step first" >&2
  exit 1
fi
for f in WCStyleTool.swift WCStyleBridge.h WCStyleBridge.m; do
  if [ ! -f "$VENDOR_SRC/$f" ]; then
    echo "[wc] missing vendor file $VENDOR_SRC/$f" >&2
    exit 1
  fi
done

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "[wc] fetching WCLab $WC_SHA"
curl -fsSL --retry 4 --max-time 180 \
  "https://codeload.github.com/huami1314/WCLab/tar.gz/$WC_SHA" -o "$TMP/wc.tgz"
mkdir -p "$TMP/ups"
tar -xzf "$TMP/wc.tgz" -C "$TMP/ups" --strip-components=1

mkdir -p Sources/Access Sources/Resources

# 仅引入实验引擎 + 沙盒通道所需的最小文件集合。
# worse_query 不复制：复用 GestaltX 已拉取并参与编译的同名实现，避免重复符号。
for base in WCSandbox WCHotd0g WCLSDatabase WCLSParser ExptStore WCLabExptEngine; do
  install -m 0644 "$TMP/ups/Sources/Core/$base.h" "Sources/Access/$base.h"
  install -m 0644 "$TMP/ups/Sources/Core/$base.m" "Sources/Access/$base.m"
done
install -m 0644 "$TMP/ups/Sources/Resources/WCLabFeatures.json" \
  Sources/Resources/WCLabFeatures.json

# 我们自己的薄封装与 SwiftUI 页面。
install -m 0644 "$VENDOR_SRC/WCStyleBridge.h" Sources/Access/WCStyleBridge.h
install -m 0644 "$VENDOR_SRC/WCStyleBridge.m" Sources/Access/WCStyleBridge.m
install -m 0644 "$VENDOR_SRC/WCStyleTool.swift" Sources/App/WCStyleTool.swift

# 桥接头：让 Swift 可见 WCStyleBridge。
BRIDGE="Sources/Access/CardFace-Bridging-Header.h"
touch "$BRIDGE"
if ! grep -q 'WCStyleBridge.h' "$BRIDGE"; then
  printf '\n#import "WCStyleBridge.h"\n' >> "$BRIDGE"
fi

# 工具页入口。ToolsView.swift 已被上游合并步骤整体重写，锚点为其中的钱包分区。
python3 - <<'PY'
path = 'Sources/App/ToolsView.swift'
src = open(path, encoding='utf-8').read()

if 'WCStyleTool()' in src:
    print('[wc] tools entry already present')
else:
    needle = 'Section(L("Wallet")) {'
    count = src.count(needle)
    assert count == 1, f'wallet section anchor count={count}, expected 1'

    i = src.index(needle)
    line_start = src.rfind('\n', 0, i) + 1
    indent = src[line_start:i]

    block = (
        indent + 'Section {\n'
        + indent + '    NavigationLink {\n'
        + indent + '        WCStyleTool()\n'
        + indent + '    } label: {\n'
        + indent + '        ToolRow(icon: "message.fill",\n'
        + indent + '                title: "微信风格",\n'
        + indent + '                detail: "液态玻璃界面等实验开关")\n'
        + indent + '    }\n'
        + indent + '}\n\n'
    )
    src = src[:line_start] + block + src[line_start:]
    open(path, 'w', encoding='utf-8').write(src)
    print('[wc] tools entry inserted')
PY

# 首页布局：个性化分组上移到工具分组之前，并暂时隐藏授权/卡密状态卡片。
python3 - <<'PY'
path = 'Sources/App/ToolsView.swift'
src = open(path, encoding='utf-8').read()

def brace_end(text, open_index):
    depth = 0
    quote = None
    escaped = False
    i = open_index
    while i < len(text):
        c = text[i]
        if quote is not None:
            if escaped:
                escaped = False
            elif c == '\\':
                escaped = True
            elif c == quote:
                quote = None
        else:
            if c in ('"', "'"):
                quote = c
            elif c == '{':
                depth += 1
            elif c == '}':
                depth -= 1
                if depth == 0:
                    return i
        i += 1
    raise RuntimeError('unbalanced braces in ToolsView')

def line_start(text, index):
    return text.rfind('\n', 0, index) + 1

utility_anchor = 'ForEach(utilityTools)'
feature_anchor = 'if FeatureGate.supported {'
if utility_anchor in src and feature_anchor in src:
    u_for = src.index(utility_anchor)
    u_marker = src.rfind('Section {', 0, u_for)
    assert u_marker != -1, 'utility section marker missing'
    u_end = brace_end(src, src.index('{', u_marker))
    u_ls = line_start(src, u_marker)

    p_if = src.index(feature_anchor)
    p_end = brace_end(src, src.index('{', p_if))
    p_ls = line_start(src, p_if)

    if u_ls < p_ls:
        utility_block = src[u_ls:u_end + 1]
        personal_block = src[p_ls:p_end + 1]
        src = src[:u_ls] + personal_block + '\n\n' + utility_block + src[p_end + 1:]
        print('[ui] personalization moved before utility tools')
    else:
        print('[ui] home section order already adjusted')
else:
    raise RuntimeError('home section anchors missing')

license_anchor = 'Text("授权状态")'
if license_anchor in src:
    l_text = src.index(license_anchor)
    l_marker = src.rfind('Section {', 0, l_text)
    assert l_marker != -1, 'license section marker missing'
    l_end = brace_end(src, src.index('{', l_marker))
    l_ls = line_start(src, l_marker)
    src = src[:l_ls] + src[l_end + 1:]
    print('[ui] license status section hidden')
else:
    print('[ui] license status section already hidden')

assert '自定义锁屏壁纸' in src
assert 'ForEach(utilityTools)' in src
assert src.index('自定义锁屏壁纸') < src.index('ForEach(utilityTools)')
assert license_anchor not in src
open(path, 'w', encoding='utf-8').write(src)
PY

# 编译前自检。
grep -q 'struct WCStyleTool' Sources/App/WCStyleTool.swift
grep -q 'WCStyleBridge.h' "$BRIDGE"
grep -q 'WCStyleTool()' Sources/App/ToolsView.swift
for f in WCSandbox.m WCHotd0g.m WCLSDatabase.m WCLSParser.m ExptStore.m WCLabExptEngine.m WCStyleBridge.m; do
  test -s "Sources/Access/$f" || { echo "[wc] $f missing" >&2; exit 1; }
done
python3 -c "import json;json.load(open('Sources/Resources/WCLabFeatures.json'))"

echo "[wc] integration complete"
