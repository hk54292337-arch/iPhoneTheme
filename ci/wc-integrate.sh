#!/usr/bin/env bash
# CI 入口：先执行已固定的微信风格/授权 UI 集成，再执行 Siri 大模型助手补丁。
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

SIRI_PATCH="$SCRIPT_DIR/siri-llm-integrate.sh"
if [ -f "$SIRI_PATCH" ]; then
  bash "$SIRI_PATCH"
else
  echo "[siri-llm] integration script missing" >&2
  exit 1
fi
