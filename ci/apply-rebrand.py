#!/usr/bin/env python3
from pathlib import Path

root = Path(__file__).resolve().parent.parent
wf = root / '.github/workflows/build.yml'
s = wf.read_text(encoding='utf-8')

if 'name: Patch branding' not in s:
    old_icon = '      ICON: https://gggggka.bond/appicon.png\n'
    assert s.count(old_icon) == 1, 'icon env anchor'
    s = s.replace(old_icon, '      ICON: https://aka.doubaocdn.com/s/evhQMwqt1n\n', 1)

    old_fetch = '''          if curl -fsSL --max-time 90 "$ICON" -o app/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon.png; then
            echo "icon replaced"
          else
            echo "icon download failed, keep upstream icon"
          fi
'''
    new_fetch = '''          curl -fsSL --retry 4 --max-time 120 "$ICON" -o app/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
          python3 - <<'PYICON'
          from pathlib import Path
          raw = Path("app/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon.png").read_bytes()
          assert raw[:8] == b"\\x89PNG\\r\\n\\x1a\\n" and len(raw) > 100000, "invalid app icon payload"
          print("icon replaced", len(raw))
          PYICON
'''
    assert s.count(old_fetch) == 1, 'icon fetch anchor'
    s = s.replace(old_fetch, new_fetch, 1)

    anchor = '      - name: Patch hide tab bar\n'
    brand = '''      - name: Patch branding
        working-directory: app
        run: |
          python3 - <<'PY'
          from pathlib import Path
          import plistlib

          for path in [Path('Info.plist'), Path('Sources/ShareExtension/Info.plist')]:
              data = plistlib.loads(path.read_bytes())
              data['CFBundleDisplayName'] = 'IOS工具'
              if path == Path('Info.plist'):
                  data['CFBundleName'] = 'IOS工具'
              path.write_bytes(plistlib.dumps(data))

          brand = Path('Sources/App/Brand.swift')
          src = brand.read_text(encoding='utf-8')
          old = '    static let name = "iPhone主题"'
          assert src.count(old) == 1, 'brand name anchor'
          brand.write_text(src.replace(old, '    static let name = "IOS工具"', 1), encoding='utf-8')

          share = Path('Sources/ShareExtension/ShareViewController.swift')
          src = share.read_text(encoding='utf-8')
          old = '        label.text = "iPhone主题"'
          assert src.count(old) == 1, 'share label anchor'
          share.write_text(src.replace(old, '        label.text = "IOS工具"', 1), encoding='utf-8')

          replacements = {
              Path('Sources/Resources/en.lproj/Localizable.strings'): (
                  '"A toolbox for your iPhone" = "A toolbox for your iPhone";',
                  '"A toolbox for your iPhone" = "IOS工具";'),
              Path('Sources/Resources/zh-Hans.lproj/Localizable.strings'): (
                  '"A toolbox for your iPhone" = "iPhone 多功能工具";',
                  '"A toolbox for your iPhone" = "IOS工具";'),
              Path('Sources/Resources/zh-Hant.lproj/Localizable.strings'): (
                  '"A toolbox for your iPhone" = "iPhone 多功能工具";',
                  '"A toolbox for your iPhone" = "IOS工具";'),
          }
          for path, (old, new) in replacements.items():
              src = path.read_text(encoding='utf-8')
              assert old in src, f'localization anchor missing in {path}'
              path.write_text(src.replace(old, new), encoding='utf-8')

          for path in [Path('Info.plist'), Path('Sources/ShareExtension/Info.plist'),
                       Path('Sources/App/Brand.swift'), Path('Sources/ShareExtension/ShareViewController.swift'),
                       Path('Sources/Resources/en.lproj/Localizable.strings'),
                       Path('Sources/Resources/zh-Hans.lproj/Localizable.strings'),
                       Path('Sources/Resources/zh-Hant.lproj/Localizable.strings')]:
              text = path.read_text(encoding='utf-8')
              assert 'iPhone主题' not in text and 'iPhone 多功能工具' not in text, f'old brand remained in {path}'
              assert 'IOS工具' in text, f'new brand missing in {path}'
          print('patched branding: IOS工具')
          PY
          plutil -p Info.plist | grep -q 'IOS工具'
          grep -q 'static let name = "IOS工具"' Sources/App/Brand.swift

'''
    assert s.count(anchor) == 1, 'brand step anchor'
    s = s.replace(anchor, brand + anchor, 1)

    s = s.replace('$RUNNER_TEMP/iPhoneTheme.ipa', '$RUNNER_TEMP/IOS工具.ipa')
    s = s.replace('${{ runner.temp }}/iPhoneTheme.ipa', '${{ runner.temp }}/IOS工具.ipa')
    s = s.replace('name: iPhoneTheme-ipa', 'name: IOS工具-ipa')
    s = s.replace('--title "iPhone主题 未签名IPA v0.5.1"', '--title "IOS工具 未签名IPA v0.5.1"')
    old_notes = '--notes "v0.5.1：合并上游 Facet v0.2.3（iPhone Duo 自适应、零售机相机/系统开关、ToneStore 修复）；新增微信风格开关（hotd0g 新通道默认，可切换兼容通道，失败自动回退）；保留原有全部功能与免卡密版本。"'
    new_notes = '--notes "IOS工具 未签名IPA v0.5.1：更名为 IOS工具并更换应用图标；新增液态玻璃APP（微信 / QQ / 微博 / 淘宝 / 小红书，不含 X）；保留原有全部功能与授权逻辑。"'
    assert s.count(old_notes) == 1, 'release notes anchor'
    s = s.replace(old_notes, new_notes, 1)
    assert 'iPhoneTheme.ipa' not in s and 'iPhone主题 未签名IPA' not in s
    wf.write_text(s, encoding='utf-8')
    print('build workflow patched')

readme = root / 'README.md'
if readme.exists():
    r = readme.read_text(encoding='utf-8')
    r = r.replace('iPhone主题 - 未签名 IPA 构建', 'IOS工具（原 iPhone主题）- 未签名 IPA 构建')
    readme.write_text(r, encoding='utf-8')
