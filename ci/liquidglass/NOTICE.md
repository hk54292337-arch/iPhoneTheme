# Third-party notice: LiquidGlassHelper

The multi-app Liquid Glass integration in this folder is adapted from:

- Project: `zhosix/LiquidGlassHelper` v1.0.2
- Repository: https://github.com/zhosix/LiquidGlassHelper
- Pinned source commit: `03c8436d24d8063a28559f06204b95cf87dda0da`
- License: GNU General Public License v3.0 (copied to `LICENSES/GPL-3.0.txt` during CI)
- Upstream authors / projects credited by LiquidGlassHelper: `lostfnm/hotd0g`, `iOSVNNews/M7C10`, `PIE-xu/WCDuoGlass`
- Additional format references noted in upstream source: `QQGlassHelper`, `WBDuoGlass`, `XHSDuoGlass`, `GlassHelper-Rebuilt`, `RedGlassSwitch`

Modifications for iPhoneTheme / Facet:

1. Removed X/Twitter support (`TwitterArchive`, twitter probe/apply and UI route) from this integration.
2. Reused the existing iPhoneTheme `WCSandbox` / `hotd0g` layer for app-container enumeration instead of bundling a second sandbox backend.
3. Added a SwiftUI hub named “液态玻璃APP” with separate settings pages for 微信, QQ, 微博, 淘宝, 小红书.
4. Replaced the zlib dependency in XHSConfig with a local CRC32 helper.
5. Kept all attribution and GPL-3.0 notices in source code and repository files; no third-party license page is exposed in the app UI by user request.

This folder and the derived source files remain under GPL-3.0.
