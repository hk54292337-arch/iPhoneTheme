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

# 编译前自检。
grep -q 'struct WCStyleTool' Sources/App/WCStyleTool.swift
grep -q 'WCStyleBridge.h' "$BRIDGE"
grep -q 'WCStyleTool()' Sources/App/ToolsView.swift
for f in WCSandbox.m WCHotd0g.m WCLSDatabase.m WCLSParser.m ExptStore.m WCLabExptEngine.m WCStyleBridge.m; do
  test -s "Sources/Access/$f" || { echo "[wc] $f missing" >&2; exit 1; }
done
python3 -c "import json;json.load(open('Sources/Resources/WCLabFeatures.json'))"

echo "[wc] integration complete"
