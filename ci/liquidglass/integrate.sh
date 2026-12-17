#!/usr/bin/env bash
# Integrate multi-app Liquid Glass sources and the “液态玻璃APP” hub entry into Facet.
# Upstream code is fetched from pinned zhosix/LiquidGlassHelper v1.0.2 (GPL-3.0);
# X/Twitter support is removed. License/attribution stay in source files, never in App UI.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UPSTREAM_SHA="03c8436d24d8063a28559f06204b95cf87dda0da"

if [ ! -f project.yml ] || [ ! -d Sources ]; then
  echo "[liquidglass] must run inside Facet source root" >&2
  exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
echo "[liquidglass] fetching LiquidGlassHelper $UPSTREAM_SHA"
curl -fsSL --retry 4 --max-time 180 \
  "https://codeload.github.com/zhosix/LiquidGlassHelper/tar.gz/${UPSTREAM_SHA}" \
  -o "$TMP/upstream.tgz"
mkdir -p "$TMP/up"
tar -xzf "$TMP/upstream.tgz" -C "$TMP/up" --strip-components=1
for f in QQGlass.h QQGlass.m XHSConfig.h XHSConfig.m XHS.swift ExtraApps.swift LICENSE; do
  test -s "$TMP/up/Sources/$f" 2>/dev/null || test -s "$TMP/up/$f" || { echo "[liquidglass] upstream missing $f" >&2; exit 1; }
done

mkdir -p Sources/Access Sources/App LICENSES
install -m 0644 "$SCRIPT_DIR/AppContainer.h" Sources/Access/AppContainer.h
install -m 0644 "$SCRIPT_DIR/AppContainer.m" Sources/Access/AppContainer.m
install -m 0644 "$SCRIPT_DIR/LiquidGlassBridge.h" Sources/Access/LiquidGlassBridge.h
install -m 0644 "$SCRIPT_DIR/LiquidGlassUI.swift" Sources/App/LiquidGlassUI.swift
install -m 0644 "$SCRIPT_DIR/NOTICE.md" LICENSES/LiquidGlassHelper-NOTICE.md
install -m 0644 "$TMP/up/LICENSE" LICENSES/GPL-3.0.txt

# Vendor upstream sources with attribution headers kept inside source code.
python3 - "$TMP/up" <<'PY'
from pathlib import Path
import sys
up = Path(sys.argv[1])
notices = {
    'Sources/QQGlass.h': '// GPL-3.0 notice: adapted from zhosix/LiquidGlassHelper v1.0.2 (https://github.com/zhosix/LiquidGlassHelper).\n',
    'Sources/QQGlass.m': '// GPL-3.0 notice: adapted from zhosix/LiquidGlassHelper v1.0.2 (https://github.com/zhosix/LiquidGlassHelper),\n// which credits lostfnm/hotd0g, iOSVNNews/M7C10 and PIE-xu/WCDuoGlass. Modified for iPhoneTheme.\n',
    'Sources/XHSConfig.h': '// GPL-3.0 notice: adapted from zhosix/LiquidGlassHelper v1.0.2 (https://github.com/zhosix/LiquidGlassHelper).\n',
    'Sources/XHSConfig.m': '// GPL-3.0 notice: adapted from zhosix/LiquidGlassHelper v1.0.2 (https://github.com/zhosix/LiquidGlassHelper);\n// upstream notes MMKV format reference RedGlassSwitch (GPL-3.0).\n',
    'Sources/XHS.swift': '// GPL-3.0 notice: adapted from zhosix/LiquidGlassHelper v1.0.2 (https://github.com/zhosix/LiquidGlassHelper);\n// upstream notes page scheme reference RedGlassSwitch phone-profile (GPL-3.0).\n',
    'Sources/ExtraApps.swift': '// GPL-3.0 notice: adapted from zhosix/LiquidGlassHelper v1.0.2 (https://github.com/zhosix/LiquidGlassHelper).\n// X support was removed for iPhoneTheme.\n',
}
for rel, header in notices.items():
    src = (up / rel).read_text(encoding='utf-8')
    if 'GPL-3.0 notice' not in src[:400]:
        src = header + src
    if rel == 'Sources/XHSConfig.m':
        # Remove the zlib link dependency; use a small standard CRC32 implementation.
        src = src.replace('#import <zlib.h>', '''#include <string.h>
#include <dispatch/dispatch.h>

static uint32_t XHSCrc32(const uint8_t *data, NSUInteger length) {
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
}''')
        src = src.replace('crc32(0, payload.bytes, (uInt)payload.length)', 'XHSCrc32(payload.bytes, payload.length)')
        assert 'crc32(' not in src.replace('XHSCrc32(', '')
    if rel == 'Sources/ExtraApps.swift':
        src = src.replace('struct ExtraAppInfo: Identifiable, Equatable {', 'struct ExtraAppInfo: Identifiable, Equatable, Sendable {')
        # Remove X/Twitter enum cases, switch arms and implementation block.
        src = src.replace('    case twitter\n', '')
        src = src.replace('        case .twitter: return "X"\n', '')
        src = src.replace('        case .twitter: return "xmark"\n', '')
        src = src.replace('        case .twitter: return twitterProbe()\n', '')
        old_arm = '''            case .twitter:
                try twitterApply(enabled)
                return (true, enabled ? "X 已开启。请彻底退出 X，再重新打开。" : "X 已关闭。请彻底退出 X，再重新打开。")
'''
        assert old_arm in src, 'twitter switch arm anchor missing'
        src = src.replace(old_arm, '')
        start = src.index('// MARK: - X / Twitter')
        end = src.index('// MARK: - 微博')
        src = src[:start] + src[end:]
        src = src.replace('第三方应用的液态玻璃本地配置开关：淘宝、X、微博、小红书。',
                          '第三方应用的液态玻璃本地配置开关：淘宝、微博、小红书（已排除 X）。')
        assert 'twitterApply' not in src and 'TwitterArchive' not in src
    target = Path('Sources/App' if rel.endswith('.swift') else 'Sources/Access') / Path(rel).name
    target.write_text(src, encoding='utf-8')
    print(f'[liquidglass] prepared {target}')
PY

# Compatibility shim: recent BattLab PowerlogReader uses Lf(_:_:) and may drop manufactureWeekText.
if [ -f Sources/Core/PowerlogReader.swift ] && grep -q 'Lf(' Sources/Core/PowerlogReader.swift; then
  if ! grep -Rqs 'func Lf' Sources; then
    cat > Sources/Core/PowerlogL10n.swift <<'SWIFT'
// Build compatibility shim for BattLab PowerlogReader localization calls.
import Foundation

func Lf(_ key: String, _ args: CVarArg...) -> String {
    String(format: NSLocalizedString(key, comment: ""), arguments: args)
}
SWIFT
    if ! grep -q 'manufactureWeekText' Sources/Core/PowerlogReader.swift; then
      cat >> Sources/Core/PowerlogL10n.swift <<'SWIFT'

extension BatteryReport {
    /// Restores the computed display field removed by the newer BattLab parser.
    var manufactureWeekText: String? {
        guard let w = weekMfd, w > 0 else { return nil }
        let yearDigit = w / 100
        let week = w % 100
        let year = yearDigit < 10 ? 2020 + yearDigit : 2000 + yearDigit
        return "\(year) 年第 \(week) 周"
    }
}
SWIFT
    fi
    echo "[liquidglass] added PowerlogReader compatibility shim"
  fi
fi

# Bridge header for Swift.
BRIDGE="Sources/Access/CardFace-Bridging-Header.h"
touch "$BRIDGE"
if ! grep -q 'LiquidGlassBridge.h' "$BRIDGE"; then
  printf '\n#import "LiquidGlassBridge.h"\n' >> "$BRIDGE"
fi

# Replace the old single-app 微信风格 entry with the new 液态玻璃APP hub entry.
python3 - <<'PY'
from pathlib import Path
path = Path('Sources/App/ToolsView.swift')
src = path.read_text(encoding='utf-8')
old = '''            Section {
                NavigationLink {
                    WCStyleTool()
                } label: {
                    ToolRow(icon: "message.fill",
                            title: "微信风格",
                            detail: "液态玻璃界面等实验开关")
                }
            }'''
new = '''            Section {
                NavigationLink {
                    LiquidGlassHubView()
                } label: {
                    ToolRow(icon: "sparkles.rectangle.stack.fill",
                            title: "液态玻璃APP",
                            detail: "微信 / QQ / 微博 / 淘宝 / 小红书")
                }
            }'''
if 'LiquidGlassHubView()' not in src:
    count = src.count(old)
    assert count == 1, f'old WeChat entry anchor count={count}, expected 1'
    src = src.replace(old, new, 1)
    path.write_text(src, encoding='utf-8')
    print('[liquidglass] ToolsView entry replaced with 液态玻璃APP hub')
else:
    print('[liquidglass] hub entry already present')
PY

# Self-checks before compile.
grep -q 'struct LiquidGlassHubView' Sources/App/LiquidGlassUI.swift
grep -q 'LiquidGlassHubView()' Sources/App/ToolsView.swift
grep -q '液态玻璃APP' Sources/App/ToolsView.swift
grep -q 'struct WCStyleTool' Sources/App/WCStyleTool.swift
grep -q 'enum ExtraAppsStore' Sources/App/ExtraApps.swift
grep -q 'struct QQLiquidGlassView' Sources/App/LiquidGlassUI.swift
grep -q 'LiquidGlassBridge.h' "$BRIDGE"
for f in AppContainer.m QQGlass.m XHSConfig.m; do test -s "Sources/Access/$f"; done
for f in ExtraApps.swift XHS.swift LiquidGlassUI.swift; do test -s "Sources/App/$f"; done
test -s LICENSES/GPL-3.0.txt
test -s LICENSES/LiquidGlassHelper-NOTICE.md
if grep -RqE 'TwitterArchive|twitterContainers|twitterProbe|twitterApply|TFSFeatureSwitches|com\.atebits' Sources/App/LiquidGlassUI.swift Sources/App/ExtraApps.swift Sources/App/XHS.swift Sources/Access/QQGlass.m Sources/Access/AppContainer.m; then
  echo "[liquidglass] X/Twitter code leaked into build" >&2
  exit 1
fi
echo "[liquidglass] integration complete"
