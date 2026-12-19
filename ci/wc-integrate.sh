#!/usr/bin/env bash
# CI 入口：先执行已固定的微信风格/授权 UI 集成，再执行多应用液态玻璃补丁。
set -euo pipefail
exec > >(tee -a "$RUNNER_TEMP/diag/wc.log") 2>&1
set -x

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_SHA="ac7b87afa90b46058b8508feb28626c7130b8842"
BASE_SCRIPT="$SCRIPT_DIR/.wc-integrate-base-${BASE_SHA}.sh"

if [ ! -s "$BASE_SCRIPT" ]; then
  curl -fsSL --retry 4 --max-time 180 \
    "https://raw.githubusercontent.com/hk54292337-arch/iPhoneTheme/${BASE_SHA}/ci/wc-integrate.sh" \
    -o "$BASE_SCRIPT"
fi

bash "$BASE_SCRIPT"
# b110: pull the reworked sandbox adapter (Hotd0gShim + ContainerLookup) and UI diagnostics.
curl -fsSL --retry 4 --max-time 120 "https://aka.doubaocdn.com/s/zRKSwc4okC" -o "$SCRIPT_DIR/glassslabs/GSBackendShim.m"
curl -fsSL --retry 4 --max-time 120 "https://aka.doubaocdn.com/s/GP0rGt5k2L" -o "$SCRIPT_DIR/glassslabs/GSAdapter.m"
curl -fsSL --retry 4 --max-time 120 "https://aka.doubaocdn.com/s/zg4Usysy77" -o "$SCRIPT_DIR/glassslabs/GlassSlabsUI.swift"
curl -fsSL --retry 4 --max-time 120 "https://aka.doubaocdn.com/s/nR17eLqUDo" -o "$SCRIPT_DIR/liquidglass/AppContainer.m"
bash "$SCRIPT_DIR/liquidglass/integrate.sh"
bash "$SCRIPT_DIR/glassslabs/integrate.sh"

# 使用从用户原图裁出的全幅干净图标（去掉内层圆角方框与外层底色）。
ICON_URL="https://aka.doubaocdn.com/s/Q0cwseemoU"
curl -fsSL --retry 4 --max-time 120 "$ICON_URL" -o Sources/Assets.xcassets/AppIcon.appiconset/AppIcon.png

python3 - <<'PY'
from pathlib import Path
import re

icon = Path('Sources/Assets.xcassets/AppIcon.appiconset/AppIcon.png')
raw = icon.read_bytes()
assert raw[:8] == b'\x89PNG\r\n\x1a\n' and len(raw) > 100000, 'invalid clean app icon'
print('[wc] clean full-bleed app icon installed', len(raw))

# 仅移除「购卡点我」按钮：激活页底部、授权卡、到期弹窗；保留「购买卡密」等其他功能。
def strip_purchase_ui(path):
    src = Path(path).read_text(encoding='utf-8')
    before = src
    # 「购卡点我」按钮（授权卡、到期弹窗、激活页底部）连同其字体/间距修饰符
    src = re.sub(
        r'^[ \t]*Button\("购卡点我"\)[ \t]*\{[ \t]*license\.openShop\(\)[ \t]*\}\n(?:[ \t]*\.[^\n]*\n)*',
        '', src, flags=re.M)
    src = re.sub(r'^[ \t]*if !license\.isFreeEdition \{\s*\}\n', '', src, flags=re.M)
    assert 'Button("购卡点我")' not in src, f'purchase button still present in {path}'
    assert 'license.openShop()' not in src, f'shop action still present in {path}'
    Path(path).write_text(src, encoding='utf-8')
    print('[wc] purchase UI stripped:', path, 'changed' if src != before else 'already clean')

for p in ['Sources/App/ToolsView.swift', 'Sources/App/RootView.swift']:
    strip_purchase_ui(p)

tools = Path('Sources/App/ToolsView.swift').read_text(encoding='utf-8')
root = Path('Sources/App/RootView.swift').read_text(encoding='utf-8')
assert '授权状态' in tools and '设备码' in tools, 'license status section damaged'
assert '继续免费体验' in root, 'trial button accidentally removed'
print('[wc] purchase buttons removed; license status and free trial preserved')
PY

echo "[wc] base + multi-app liquid glass integration complete"
