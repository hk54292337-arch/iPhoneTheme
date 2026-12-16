#!/usr/bin/env bash
# Siri 大模型安装助手：在 CI 生成 ToolsView 后注入入口，并声明代理 URL Scheme。
set -euo pipefail

if [ ! -f "Sources/App/ToolsView.swift" ]; then
  if [ -f "app/Sources/App/ToolsView.swift" ]; then
    cd app
  else
    echo "[siri-llm] ToolsView.swift not found" >&2
    exit 1
  fi
fi

test -s Sources/App/SiriLLMAssistantView.swift || {
  echo "[siri-llm] SiriLLMAssistantView.swift missing" >&2
  exit 1
}

python3 - <<'PY'
from pathlib import Path

path = Path('Sources/App/ToolsView.swift')
src = path.read_text(encoding='utf-8')

if 'SiriLLMAssistantView()' not in src:
    needle = 'Section(L("Wallet")) {'
    assert src.count(needle) >= 1, 'Wallet section anchor missing'
    index = src.index(needle)
    line_start = src.rfind('\n', 0, index) + 1
    indent = src[line_start:index]

    block = f'''{indent}Section {{
{indent}    NavigationLink {{
{indent}        SiriLLMAssistantView()
{indent}    }} label: {{
{indent}        SiriLLMEntryRow()
{indent}    }}
{indent}}}

'''
    src = src[:line_start] + block + src[line_start:]
    path.write_text(src, encoding='utf-8')
    print('[siri-llm] tools entry inserted')
else:
    print('[siri-llm] tools entry already present')
PY

python3 - <<'PY'
import plistlib
from pathlib import Path

path = Path('Info.plist')
info = plistlib.loads(path.read_bytes())
schemes = info.get('LSApplicationQueriesSchemes', [])
if not isinstance(schemes, list):
    schemes = list(schemes)

for scheme in ['shadowrocket', 'surge', 'loon', 'stash', 'clash', 'quantumult-x']:
    if scheme not in schemes:
        schemes.append(scheme)

info['LSApplicationQueriesSchemes'] = schemes
path.write_bytes(plistlib.dump(info))
print('[siri-llm] URL schemes declared')
PY

grep -q 'SiriLLMAssistantView()' Sources/App/ToolsView.swift
grep -q 'SiriLLMEntryRow()' Sources/App/ToolsView.swift
grep -q 'siriLLM.selectedProxy' Sources/App/SiriLLMAssistantView.swift
python3 - <<'PY'
import plistlib
info = plistlib.load(open('Info.plist','rb'))
required = {'shadowrocket','surge','loon','stash','clash','quantumult-x'}
actual = set(info.get('LSApplicationQueriesSchemes', []))
missing = required - actual
assert not missing, f'missing schemes: {missing}'
print('[siri-llm] integration verified')
PY
