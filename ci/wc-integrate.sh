#!/usr/bin/env bash
# CI 入口：先执行已固定的微信风格/授权 UI 集成，再执行多应用液态玻璃补丁。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_SHA="ac7b87afa90b46058b8508feb28626c7130b8842"
BASE_SCRIPT="$SCRIPT_DIR/.wc-integrate-base-${BASE_SHA}.sh"

if [ ! -s "$BASE_SCRIPT" ]; then
  curl -fsSL --retry 4 --max-time 180 \
    "https://raw.githubusercontent.com/hk54292337-arch/iPhoneTheme/${BASE_SHA}/ci/wc-integrate.sh" \
    -o "$BASE_SCRIPT"
fi

bash "$BASE_SCRIPT"
bash "$SCRIPT_DIR/liquidglass/integrate.sh"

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

path = Path('Sources/App/ToolsView.swift')
src = path.read_text(encoding='utf-8')
# 移除授权卡底部与到期弹窗中的购买按钮，保留授权状态与设备码展示。
src = re.sub(r'^[ \t]*Button\("购卡点我"\)[ \t]*\{[ \t]*license\.openShop\(\)[ \t]*\}\n', '', src, flags=re.M)
src = re.sub(r'^[ \t]*if !license\.isFreeEdition \{\s*\}\n', '', src, flags=re.M)
assert '购卡点我' not in src, 'purchase button still present'
assert 'openShop()' not in src, 'shop action still present'
assert '授权状态' in src and '设备码' in src, 'license status section damaged'
path.write_text(src, encoding='utf-8')
print('[wc] purchase buttons removed')
PY

echo "[wc] base + multi-app liquid glass integration complete"
