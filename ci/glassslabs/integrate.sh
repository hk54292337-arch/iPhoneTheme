#!/usr/bin/env bash
# Integrate the extra app modules from VincentGan260/GlassForSlabs (GPL-3.0-or-later)
# into IOS工具's existing 液态玻璃APP hub: 企业微信 / 哔哩哔哩 / 大众点评 / 京东 / X / TikTok(只读检测).
# Reuses IOS工具's own hotd0g / worse_query sandbox layer (WCSandbox + AppContainer) through GSBackendShim.m.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GFS_SHA="ce11e14ee4f40572efba494d5b8e4ecf70330bdb"

if [ ! -f project.yml ] || [ ! -d Sources ]; then
  echo "[glassslabs] must run inside Facet source root" >&2
  exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
echo "[glassslabs] fetching GlassForSlabs $GFS_SHA"
curl -fsSL --retry 4 --max-time 180 \
  "https://codeload.github.com/VincentGan260/GlassForSlabs/tar.gz/${GFS_SHA}" \
  -o "$TMP/gfs.tgz"
mkdir -p "$TMP/up"
tar -xzf "$TMP/gfs.tgz" -C "$TMP/up" --strip-components=1

mkdir -p Sources/Access Sources/App LICENSES
for f in ZBBackend.h ZBStores.h ZBStoreCommon.m ZBWeComStore.m ZBBiliStore.m ZBDPStore.m ZBJDStore.m ZBXStore.m ZBTikTokStore.m; do
  test -s "$TMP/up/Sources/ObjC/$f" || { echo "[glassslabs] upstream missing $f" >&2; exit 1; }
  install -m 0644 "$TMP/up/Sources/ObjC/$f" "Sources/Access/$f"
done
install -m 0644 "$SCRIPT_DIR/GSBackendShim.m" Sources/Access/GSBackendShim.m
install -m 0644 "$SCRIPT_DIR/GSAdapter.h" Sources/Access/GSAdapter.h
install -m 0644 "$SCRIPT_DIR/GSAdapter.m" Sources/Access/GSAdapter.m
install -m 0644 "$SCRIPT_DIR/GlassSlabsUI.swift" Sources/App/GlassSlabsUI.swift
install -m 0644 "$TMP/up/LICENSE" LICENSES/GPL-3.0.txt
cat > LICENSES/GlassForSlabs-NOTICE.md <<'MD'
# Third-party notice: GlassForSlabs

Extra Liquid Glass app modules (企业微信 / 哔哩哔哩 / 大众点评 / 京东 / X / TikTok) are adapted from:

- Project: `VincentGan260/GlassForSlabs`
- Repository: https://github.com/VincentGan260/GlassForSlabs
- Pinned source commit: `ce11e14ee4f40572efba494d5b8e4ecf70330bdb`
- License: GNU GPL-3.0-or-later (copied to `LICENSES/GPL-3.0.txt` during CI)

Modifications for IOS工具:
1. The ZBBackend sandbox backend is replaced by `GSBackendShim.m`, which delegates to the existing WCSandbox/hotd0g/worse_query layer.
2. zlib CRC32 in ZBWeComStore.m replaced with a local table implementation.
3. Added `GSAdapter` + SwiftUI pages wired into the existing 液态玻璃APP hub.
MD

python3 - <<'PY'
from pathlib import Path
import re

# 1) ZBWeComStore.m: remove zlib dependency, use local CRC32.
p = Path('Sources/Access/ZBWeComStore.m')
src = p.read_text(encoding='utf-8')
if '#import <zlib.h>' in src:
    crc_impl = '''#import <stdint.h>
static uint32_t ZBCrc32(const uint8_t *data, NSUInteger length) {
    static uint32_t table[256];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i;
            for (int k = 0; k < 8; k++) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
            table[i] = c;
        }
    });
    uint32_t crc = 0xFFFFFFFFu;
    for (NSUInteger i = 0; i < length; i++) crc = table[(crc ^ data[i]) & 0xFF] ^ (crc >> 8);
    return crc ^ 0xFFFFFFFFu;
}
'''
    src = src.replace('#import <zlib.h>', crc_impl, 1)
src = re.sub(r'\(uint32_t\)crc32\(0L,\s*([^,]+),\s*\(uInt\)([^)]+)\)', r'ZBCrc32((const uint8_t *)(\1), (NSUInteger)(\2))', src)
assert 'crc32(0L' not in src, 'crc32 still referenced'
p.write_text(src, encoding='utf-8')
print('[glassslabs] patched ZBWeComStore zlib usage')

# 2) ZBStoreCommon.m: replace ZBCloudDriveGrant tail (hd_grant API differs in IOS工具).
p = Path('Sources/Access/ZBStoreCommon.m')
src = p.read_text(encoding='utf-8')
idx = src.find('int64_t ZBCloudDriveGrant')
assert idx > 0, 'ZBCloudDriveGrant anchor missing'
src = src[:idx] + '''int64_t ZBCloudDriveGrant(NSString *path) {
    if (!path.length) return -1;
    return [ZBBackend.shared grantAccess:path];
}
'''
p.write_text(src, encoding='utf-8')
print('[glassslabs] patched ZBCloudDriveGrant')

# 3) Bridging header.
br = Path('Sources/Access/CardFace-Bridging-Header.h')
br.parent.mkdir(parents=True, exist_ok=True)
text = br.read_text(encoding='utf-8') if br.exists() else ''
if 'GSAdapter.h' not in text:
    text += '\n#import "GSAdapter.h"\n'
    br.write_text(text, encoding='utf-8')
print('[glassslabs] bridging header updated')

# 4) Hub entries in LiquidGlassUI.swift.
hub = Path('Sources/App/LiquidGlassUI.swift')
src = hub.read_text(encoding='utf-8')
anchor = '''                NavigationLink {
                    XiaohongshuLiquidGlassView()
                } label: {
                    ToolRow(icon: "book.fill",
                            title: "小红书",
                            detail: "配置快照与 MMKV 液态玻璃开关")
                }
'''
extra = '''                NavigationLink {
                    WeComLiquidGlassView()
                } label: {
                    ToolRow(icon: "building.2.fill",
                            title: "企业微信",
                            detail: "偏好记忆库液态玻璃开关")
                }
                NavigationLink {
                    BiliLiquidGlassView()
                } label: {
                    ToolRow(icon: "play.tv.fill",
                            title: "哔哩哔哩",
                            detail: "国内版 / 国际版底栏液态玻璃开关")
                }
                NavigationLink {
                    DianpingLiquidGlassView()
                } label: {
                    ToolRow(icon: "fork.knife",
                            title: "大众点评",
                            detail: "首页液态玻璃底栏开关")
                }
                NavigationLink {
                    JDLiquidGlassView()
                } label: {
                    ToolRow(icon: "cart.fill",
                            title: "京东",
                            detail: "主题与导航栏液态玻璃开关")
                }
                NavigationLink {
                    XLiquidGlassView()
                } label: {
                    ToolRow(icon: "at",
                            title: "X",
                            detail: "账号灰度缓存液态玻璃开关")
                }
                NavigationLink {
                    TikTokLiquidGlassView()
                } label: {
                    ToolRow(icon: "music.note",
                            title: "TikTok",
                            detail: "当前仅只读检测")
                }
'''
if 'WeComLiquidGlassView()' not in src:
    assert src.count(anchor) == 1, f'hub anchor count={src.count(anchor)}'
    src = src.replace(anchor, anchor + extra, 1)
    hub.write_text(src, encoding='utf-8')
    print('[glassslabs] hub entries added')
else:
    print('[glassslabs] hub entries already present')

# 5) Update tool row detail in ToolsView.
tv = Path('Sources/App/ToolsView.swift')
ts = tv.read_text(encoding='utf-8')
old_detail = 'detail: "微信 / QQ / 微博 / 淘宝 / 小红书")'
new_detail = 'detail: "微信 / QQ / 企业微信 / B站 / 点评 / 京东 / 微博 / 淘宝 / 小红书 / X")'
if old_detail in ts:
    ts = ts.replace(old_detail, new_detail, 1)
    tv.write_text(ts, encoding='utf-8')
    print('[glassslabs] ToolsView detail updated')
PY

# Self checks.
for f in Sources/Access/ZBStoreCommon.m Sources/Access/GSBackendShim.m Sources/Access/GSAdapter.m Sources/App/GlassSlabsUI.swift; do
  test -s "$f" || { echo "[glassslabs] missing $f" >&2; exit 1; }
done
grep -q 'GSInspectApp' Sources/Access/CardFace-Bridging-Header.h
grep -q 'WeComLiquidGlassView()' Sources/App/LiquidGlassUI.swift
echo "[glassslabs] integration complete"
