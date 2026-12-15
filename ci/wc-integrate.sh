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

# 首页布局：个性化分组上移到工具分组之前，保留底部授权/剩余时长卡片。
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
assert license_anchor in src, 'license status section missing from generated ToolsView'
assert 'remainingText' in src, 'license remaining duration text missing'

assert '自定义锁屏壁纸' in src
assert 'ForEach(utilityTools)' in src
assert src.index('自定义锁屏壁纸') < src.index('ForEach(utilityTools)')
assert license_anchor in src
open(path, 'w', encoding='utf-8').write(src)
print('[ui] home order adjusted; license status section preserved')
PY

# 授权状态下方显示 8 位设备码（取自服务端 device_id，便于客服定位延期）。
python3 - <<'PY'
from pathlib import Path
import re

path = Path('Sources/App/ToolsView.swift')
src = path.read_text(encoding='utf-8')

if '设备码' not in src:
    match = re.search(r'(?m)^(\s*)if !license\.isFreeEdition \{', src)
    assert match, 'purchase button anchor missing for device code'
    indent = match.group(1)
    code_line = (
        indent
        + 'Text("设备码 \\(String(license.deviceID.replacingOccurrences(of: "-", with: "").prefix(8).uppercased()))")\n'
        + indent + '    .font(.caption)\n'
        + indent + '    .foregroundStyle(.secondary)\n'
        + indent + '    .textSelection(.enabled)\n\n'
    )
    src = src[:match.start()] + code_line + src[match.start():]
    path.write_text(src, encoding='utf-8')
    print('[ui] device support code inserted under license status')
else:
    print('[ui] device support code already present')
PY

# 首页公告作为普通列表分组插入；彻底移除“打赏作者”入口；居中弹层适配。
rm -f Sources/Resources/FreeEdition.txt
test ! -e Sources/Resources/FreeEdition.txt

python3 - <<'PY'
from pathlib import Path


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
    raise RuntimeError('unbalanced braces while patching SwiftUI view')


# ToolsView：公告/更新作为普通列表分组插入，删除整个打赏作者 Section。
tools = Path('Sources/App/ToolsView.swift')
src = tools.read_text(encoding='utf-8')

if 'HomeFeedSection()' not in src:
    needle = 'List {'
    assert needle in src, 'List anchor missing'
    src = src.replace(needle, needle + '\n                        HomeFeedSection()', 1)

tip_markers = [
    "NotificationCenter.default.post(name: .facetShowTip",
    'cup.and.saucer.fill',
    '打赏作者',
]
tip_positions = [src.index(marker) for marker in tip_markers if marker in src]
if tip_positions:
    tip_pos = min(tip_positions)
    section_marker = src.rfind('Section {', 0, tip_pos)
    assert section_marker != -1, 'tip section marker missing'
    section_brace = src.index('{', section_marker)
    section_end = brace_end(src, section_brace)
    section_start = src.rfind('\n', 0, section_marker) + 1
    removal_end = section_end + 1
    # 同时吃掉 Section 后面的一个空行，避免首页顶部留下大块空白。
    if src[removal_end:removal_end + 2] == '\n\n':
        removal_end += 1
    src = src[:section_start] + src[removal_end:]
    print('[ui] tip author section removed')
else:
    print('[ui] tip author section already removed')

assert '打赏作者' not in src, 'tip author title still present'
assert 'facetShowTip' not in src, 'tip action still present in ToolsView'
assert 'HomeFeedSection()' in src
tools.write_text(src, encoding='utf-8')

# RootView：移除顶部悬浮公告条，挂载全局居中卡片层；激活页换成居中卡片。
root = Path('Sources/App/RootView.swift')
rsrc = root.read_text(encoding='utf-8')

old_inset = '        .safeAreaInset(edge: .top, spacing: 0) { UpdateBanner() }\n'
if old_inset in rsrc:
    rsrc = rsrc.replace(old_inset, '', 1)

overlay_anchor = '        .overlay(alignment: .bottom) { trialBar }\n'
if 'CenteredFeedOverlay()' not in rsrc:
    assert overlay_anchor in rsrc, 'trial overlay anchor missing'
    rsrc = rsrc.replace(
        overlay_anchor,
        overlay_anchor + '        .overlay { CenteredFeedOverlay() }\n',
        1,
    )

if 'CenteredActivationCard()' not in rsrc:
    assert 'ActivationView()' in rsrc, 'activation call missing'
    rsrc = rsrc.replace('ActivationView()', 'CenteredActivationCard()')

assert 'UpdateBanner()' not in rsrc
assert 'CenteredFeedOverlay()' in rsrc
assert 'CenteredActivationCard()' in rsrc
root.write_text(rsrc, encoding='utf-8')
print('[ui] feed row, centered overlays and paid activation build ready')
PY

grep -q 'HomeFeedSection()' Sources/App/ToolsView.swift
grep -q 'CenteredFeedOverlay()' Sources/App/RootView.swift
grep -q 'CenteredActivationCard()' Sources/App/RootView.swift
test -s Sources/App/CenteredLicenseUI.swift

# 编译前自检。
grep -q 'struct WCStyleTool' Sources/App/WCStyleTool.swift
grep -q 'WCStyleBridge.h' "$BRIDGE"
grep -q 'WCStyleTool()' Sources/App/ToolsView.swift
for f in WCSandbox.m WCHotd0g.m WCLSDatabase.m WCLSParser.m ExptStore.m WCLabExptEngine.m WCStyleBridge.m; do
  test -s "Sources/Access/$f" || { echo "[wc] $f missing" >&2; exit 1; }
done
python3 -c "import json;json.load(open('Sources/Resources/WCLabFeatures.json'))"
grep -q 'HomeFeedSection()' Sources/App/ToolsView.swift
grep -q '授权状态' Sources/App/ToolsView.swift
grep -q 'remainingText' Sources/App/ToolsView.swift
grep -q '设备码' Sources/App/ToolsView.swift
grep -q 'prefix(8)' Sources/App/ToolsView.swift
if grep -q '打赏作者' Sources/App/ToolsView.swift; then
  echo "[wc] tip author entry was not removed" >&2
  exit 1
fi
grep -q 'CenteredFeedOverlay()' Sources/App/RootView.swift
grep -q 'CenteredActivationCard()' Sources/App/RootView.swift
test ! -e Sources/Resources/FreeEdition.txt

echo "[wc] integration complete"
