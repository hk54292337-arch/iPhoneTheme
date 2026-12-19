//
//  GlassSlabsUI.swift
//  Extra apps ported from VincentGan260/GlassForSlabs (GPL-3.0-or-later):
//  企业微信 / 哔哩哔哩 / 大众点评 / 京东 / X.
//  Reuses the existing IOS工具 hotd0g sandbox layer through GSAdapter.
//

import SwiftUI

private struct GSAppInfo: Sendable {
    var available = false
    var enabled = false
    var message = ""
    var log = ""
}

private func GSConvert(_ raw: [String: Any]) -> GSAppInfo {
    GSAppInfo(
        available: (raw["available"] as? NSNumber)?.boolValue ?? false,
        enabled: (raw["enabled"] as? NSNumber)?.boolValue ?? false,
        message: raw["message"] as? String ?? "",
        log: raw["log"] as? String ?? ""
    )
}

@MainActor
private final class GSAppModel: ObservableObject {
    @Published var info = GSAppInfo()
    @Published var status = "正在检测…"
    @Published var notice: String?
    @Published var errorMessage: String?
    @Published var busy = false

    private var key: String

    init(key: String) {
        self.key = key
    }

    func load(key: String) async {
        self.key = key
        info = GSAppInfo()
        status = "正在检测…"
        notice = nil
        errorMessage = nil
        await rescan()
    }

    func rescan() async {
        guard !busy else { return }
        busy = true
        notice = nil
        errorMessage = nil
        let k = key
        let parsed: GSAppInfo = await Task.detached { GSConvert(GSInspectApp(k)) }.value
        info = parsed
        status = parsed.available ? (parsed.enabled ? "已开启" : "未开启") : (parsed.message.isEmpty ? "未检测到应用" : parsed.message)
        busy = false
    }

    func setEnabled(_ on: Bool) async {
        guard info.available, !busy else { return }
        busy = true
        notice = nil
        errorMessage = nil
        let k = key
        let previous = info
        var optimistic = info
        optimistic.enabled = on
        info = optimistic

        let pair: (GSAppInfo, GSAppInfo) = await Task.detached {
            let applied = GSConvert(GSApplyApp(k, on))
            let latest = GSConvert(GSInspectApp(k))
            return (applied, latest)
        }.value
        let applied = pair.0
        let refreshed = pair.1
        if applied.available || !applied.message.isEmpty {
            if !applied.available && applied.enabled == false && applied.message.contains("失败") {
                errorMessage = applied.message
            } else {
                notice = applied.message
            }
        }
        var finalInfo = refreshed
        if !applied.available && applied.message.contains("失败") { finalInfo.enabled = previous.enabled }
        info = finalInfo
        status = refreshed.available ? (refreshed.enabled ? "已开启" : "未开启") : (refreshed.message.isEmpty ? "未检测到应用" : refreshed.message)
        busy = false
    }
}

private struct GSAppPage: View {
    let appKey: String
    let title: String
    let icon: String
    let footer: String
    var readOnly: Bool = false

    @StateObject private var model: GSAppModel

    init(appKey: String, title: String, icon: String, footer: String, readOnly: Bool = false) {
        self.appKey = appKey
        self.title = title
        self.icon = icon
        self.footer = footer
        self.readOnly = readOnly
        _model = StateObject(wrappedValue: GSAppModel(key: appKey))
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("检测状态")
                    Spacer()
                    Text(model.busy && model.info.message.isEmpty ? "正在检测…" : model.status)
                        .foregroundStyle(model.info.available ? Color.secondary : Color.orange)
                }

                if !readOnly {
                    Toggle(isOn: Binding(
                        get: { model.info.enabled },
                        set: { on in Task { await model.setEnabled(on) } }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("液态玻璃")
                            Text(model.info.message.isEmpty ? "开启或关闭对应应用的液态玻璃界面" : model.info.message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!model.info.available || model.busy)
                } else {
                    Text(model.info.message.isEmpty ? "当前版本仅支持检测，暂不写入配置。" : model.info.message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Button {
                    Task { await model.rescan() }
                } label: {
                    Label("重新检测\(title)", systemImage: "arrow.clockwise")
                }
                .disabled(model.busy)

                if model.busy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在处理…").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("设置")
            } footer: {
                Text(footer)
            }

            if let notice = model.notice, !notice.isEmpty {
                Section {
                    Text(notice).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let error = model.errorMessage, !error.isEmpty {
                Section {
                    Text(error).font(.footnote).foregroundStyle(.orange)
                }
            }
            if !model.info.available && !model.busy && !model.info.message.isEmpty {
                Section {
                    Text(model.info.message + "\n请确认已安装并至少打开登录过一次，然后重新检测。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("\(title) 液态玻璃")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: appKey) {
            await model.load(key: appKey)
        }
    }
}

struct WeComLiquidGlassView: View {
    var body: some View {
        GSAppPage(
            appKey: "wecom",
            title: "企业微信",
            icon: "building.2.fill",
            footer: "开启或关闭前请先从后台彻底退出企业微信；企业微信运行期间可能覆盖本次修改。首次写入前会自动备份原始配置。"
        )
    }
}

struct BiliLiquidGlassView: View {
    @State private var intl = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("版本", selection: $intl) {
                Text("国内版").tag(false)
                Text("国际版").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            GSAppPage(
                appKey: intl ? "biliIntl" : "bili",
                title: intl ? "哔哩哔哩国际版" : "哔哩哔哩",
                icon: "play.tv.fill",
                footer: "开启或关闭前请先从后台彻底退出哔哩哔哩；首次开启会备份 dd_core_data.plist 原配置。"
            )
        }
        .navigationTitle("哔哩哔哩 液态玻璃")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DianpingLiquidGlassView: View {
    var body: some View {
        GSAppPage(
            appKey: "dp",
            title: "大众点评",
            icon: "fork.knife",
            footer: "开启或关闭前请先从后台彻底退出大众点评；仅影响首页液态玻璃底栏，首次开启会备份原始 Halo 配置。"
        )
    }
}

struct JDLiquidGlassView: View {
    var body: some View {
        GSAppPage(
            appKey: "jd",
            title: "京东",
            icon: "cart.fill",
            footer: "开启或关闭前请先从后台彻底退出京东；会修改主题与导航栏灰度配置，首次开启会自动备份。"
        )
    }
}

struct XLiquidGlassView: View {
    var body: some View {
        GSAppPage(
            appKey: "x",
            title: "X",
            icon: "at",
            footer: "开启或关闭前请先从后台彻底退出 X；按当前登录账号的灰度缓存生效，切换账号后需重新检测。"
        )
    }
}

struct TikTokLiquidGlassView: View {
    var body: some View {
        GSAppPage(
            appKey: "tiktok",
            title: "TikTok",
            icon: "music.note",
            footer: "当前版本仅支持只读检查 TikTok 液态玻璃配置，暂不写入修改。",
            readOnly: true
        )
    }
}
