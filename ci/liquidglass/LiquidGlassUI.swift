//
//  LiquidGlassUI.swift
//  多应用液态玻璃入口与分应用设置页。
//  设计遵循 iPhoneTheme 原有的 List / Section / Toggle 风格，不改动既有页面视觉。
//  Ported from zhosix/LiquidGlassHelper v1.0.2 (GPL-3.0); X support intentionally omitted.
//

import SwiftUI

// MARK: - 液态玻璃APP 总入口

struct LiquidGlassHubView: View {
    var body: some View {
        List {
            Section {
                NavigationLink {
                    WCStyleTool()
                } label: {
                    ToolRow(icon: "message.fill",
                            title: "微信",
                            detail: "液态玻璃界面等实验开关")
                }
                NavigationLink {
                    QQLiquidGlassView()
                } label: {
                    ToolRow(icon: "bubble.left.and.bubble.right.fill",
                            title: "QQ",
                            detail: "偏好与灰度配置液态玻璃开关")
                }
                NavigationLink {
                    WeiboLiquidGlassView()
                } label: {
                    ToolRow(icon: "eye.fill",
                            title: "微博",
                            detail: "AB / Alchemy 液态玻璃开关")
                }
                NavigationLink {
                    TaobaoLiquidGlassView()
                } label: {
                    ToolRow(icon: "bag.fill",
                            title: "淘宝",
                            detail: "Orange 配置液态玻璃开关")
                }
                NavigationLink {
                    XiaohongshuLiquidGlassView()
                } label: {
                    ToolRow(icon: "book.fill",
                            title: "小红书",
                            detail: "配置快照与 MMKV 液态玻璃开关")
                }
            } header: {
                Text("选择应用")
            } footer: {
                Text("每个应用独立设置。修改前请先从后台彻底退出对应应用，修改后再重新打开查看效果。")
            }

            Section {
                Text("液态玻璃依赖 iOS 26.0–27.3 RC 的本地配置机制；系统或应用更新后可能失效。开启失败时可回到对应页面重新检测。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("液态玻璃APP")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - QQ

private struct QQAccountItem: Identifiable, Equatable, Sendable {
    let uin: String
    let nickname: String
    let label: String
    let detail: String
    var id: String { uin }
}

private struct QQSnapshot: Sendable {
    let available: Bool
    let enabled: Bool
    let account: String
    let accounts: [QQAccountItem]
    let diagnostic: String
}

@MainActor
private final class QQLiquidGlassModel: ObservableObject {
    @Published var accounts: [QQAccountItem] = []
    @Published var selectedUIN: String = UserDefaults.standard.string(forKey: "liquidGlass.qq.account") ?? ""
    @Published var available = false
    @Published var enabled = false
    @Published var status = "正在检测…"
    @Published var notice: String?
    @Published var errorMessage: String?
    @Published var busy = false

    private static let accountKey = "liquidGlass.qq.account"

    nonisolated private static func fetch(preferred: String) -> QQSnapshot {
        var diag: NSString?
        let raw = WQQGlassStatus(preferred, &diag) as? [String: Any] ?? [:]
        let accountsRaw = raw["accounts"] as? [[String: Any]] ?? []
        let accounts: [QQAccountItem] = accountsRaw.compactMap { item in
            guard let uin = item["uin"] as? String, !uin.isEmpty else { return nil }
            let nickname = item["nickname"] as? String ?? ""
            let rawLabel = item["label"] as? String ?? ""
            let label = rawLabel.isEmpty ? uin : rawLabel
            let detail = item["detail"] as? String ?? ""
            return QQAccountItem(uin: uin, nickname: nickname, label: label, detail: detail)
        }
        return QQSnapshot(
            available: (raw["available"] as? NSNumber)?.boolValue ?? false,
            enabled: (raw["enabled"] as? NSNumber)?.boolValue ?? false,
            account: raw["account"] as? String ?? "",
            accounts: accounts,
            diagnostic: (diag as String?) ?? ""
        )
    }

    private func apply(_ snapshot: QQSnapshot) {
        available = snapshot.available
        accounts = snapshot.accounts
        selectedUIN = snapshot.account
        enabled = snapshot.enabled
        status = snapshot.available ? (snapshot.enabled ? "已开启" : "未开启") : "未检测到 QQ 或未登录"
        if snapshot.available, !snapshot.account.isEmpty {
            UserDefaults.standard.set(snapshot.account, forKey: Self.accountKey)
        }
    }

    func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let preferred = selectedUIN.isEmpty
            ? (UserDefaults.standard.string(forKey: Self.accountKey) ?? "")
            : selectedUIN
        let snapshot = await Task.detached { Self.fetch(preferred: preferred) }.value
        apply(snapshot)
    }

    func rescan() async {
        guard !busy else { return }
        notice = nil
        errorMessage = nil
        busy = true
        defer { busy = false }
        let snapshot = await Task.detached { Self.fetch(preferred: selectedUIN) }.value
        apply(snapshot)
    }

    func selectAccount(_ uin: String) async {
        guard !busy else { return }
        selectedUIN = uin
        UserDefaults.standard.set(uin, forKey: Self.accountKey)
        notice = nil
        errorMessage = nil
        busy = true
        defer { busy = false }
        let snapshot = await Task.detached { Self.fetch(preferred: uin) }.value
        apply(snapshot)
    }

    func setEnabled(_ on: Bool) async {
        guard available, !selectedUIN.isEmpty, !busy else { return }
        busy = true
        notice = nil
        errorMessage = nil
        enabled = on
        let uin = selectedUIN
        let label = accounts.first(where: { $0.uin == uin })?.label ?? uin

        let result: (ok: Bool, log: String) = await Task.detached { () -> (ok: Bool, log: String) in
            var log: NSString?
            let ok = WQQGlassSetEnabled(uin, on, &log)
            return (ok: ok, log: (log as String?) ?? "")
        }.value

        let snapshot = await Task.detached { Self.fetch(preferred: uin) }.value
        apply(snapshot)
        busy = false

        if result.ok {
            notice = on
                ? "QQ 账号 \(label) 已开启。请彻底退出 QQ，再重新打开。"
                : "QQ 账号 \(label) 已关闭。请彻底退出 QQ，再重新打开。"
        } else {
            errorMessage = "QQ 设置失败。请确认 QQ 已完全退出后重试。" + (result.log.isEmpty ? "" : "\n\(result.log)")
            if snapshot.available { enabled = snapshot.enabled }
        }
    }
}

struct QQLiquidGlassView: View {
    @StateObject private var model = QQLiquidGlassModel()

    var body: some View {
        List {
            Section {
                HStack {
                    Text("检测状态")
                    Spacer()
                    Text(model.status)
                        .foregroundStyle(model.available ? Color.secondary : Color.orange)
                }
                if !model.accounts.isEmpty {
                    if model.accounts.count > 1 {
                        Picker("QQ 账号", selection: Binding(
                            get: { model.selectedUIN },
                            set: { uin in Task { await model.selectAccount(uin) } }
                        )) {
                            ForEach(model.accounts) { account in
                                Text(account.label).tag(account.uin)
                            }
                        }
                        .pickerStyle(.menu)
                    } else if let account = model.accounts.first {
                        HStack {
                            Text("QQ 账号")
                            Spacer()
                            Text(account.label).foregroundStyle(.secondary)
                        }
                    }
                }
                Toggle(isOn: Binding(
                    get: { model.enabled },
                    set: { on in Task { await model.setEnabled(on) } }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("液态玻璃")
                        Text("写入 QQ 偏好设置与 UnitedConfig 灰度配置")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(!model.available || model.busy)

                Button {
                    Task { await model.rescan() }
                } label: {
                    Label("重新检测 QQ", systemImage: "arrow.clockwise")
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
                Text("开启或关闭前请先从后台彻底退出 QQ；QQ 运行期间可能覆盖本次修改。关闭时会尽量还原始配置。")
            }

            if let notice = model.notice {
                Section {
                    Text(notice).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let error = model.errorMessage {
                Section {
                    Text(error).font(.footnote).foregroundStyle(.orange)
                }
            }
            if model.available && model.accounts.isEmpty {
                Section {
                    Text("未识别到已登录的 QQ 账号。请先登录 QQ 并打开过一次，再重新检测。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("QQ 液态玻璃")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model.accounts.isEmpty { await model.load() }
        }
    }
}

// MARK: - 微博 / 淘宝 / 小红书

@MainActor
private final class ExtraLiquidGlassModel: ObservableObject {
    @Published var info: ExtraAppInfo?
    @Published var notice: String?
    @Published var errorMessage: String?
    @Published var busy = false

    private var appID = ""

    func load(appID: String) async {
        self.appID = appID
        notice = nil
        errorMessage = nil
        await rescan()
    }

    func rescan() async {
        guard !appID.isEmpty, !busy else { return }
        busy = true
        let id = appID
        let probed: ExtraAppInfo = await Task.detached {
            ExtraAppsStore.probeSingle(id)
        }.value
        info = probed
        busy = false
    }

    func setEnabled(_ on: Bool) async {
        guard let current = info, current.available, !busy else { return }
        busy = true
        notice = nil
        errorMessage = nil
        var optimistic = current
        optimistic.enabled = on
        info = optimistic
        let id = appID

        let result: (ok: Bool, detail: String) = await Task.detached {
            ExtraAppsStore.setEnabled(id, on)
        }.value
        let probed: ExtraAppInfo = await Task.detached {
            ExtraAppsStore.probeSingle(id)
        }.value
        var updated = probed
        if result.ok {
            notice = result.detail
        } else {
            errorMessage = result.detail
            updated.enabled = current.enabled
        }
        info = updated
        busy = false
    }
}

private struct ExtraLiquidGlassPage: View {
    let appID: String
    let title: String
    let icon: String
    let tint: Color
    let footer: String

    @StateObject private var model = ExtraLiquidGlassModel()

    private var available: Bool { model.info?.available ?? false }
    private var enabled: Bool { model.info?.enabled ?? false }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                        Text(model.busy && model.info == nil ? "正在检测…" : (model.info?.status ?? "正在检测…"))
                            .font(.caption)
                            .foregroundStyle(available ? Color.secondary : Color.orange)
                    }
                    Spacer()
                }

                Toggle(isOn: Binding(
                    get: { enabled },
                    set: { on in Task { await model.setEnabled(on) } }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("开启液态玻璃")
                        if let detail = model.info?.detail, !detail.isEmpty {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(!available || model.busy)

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

            if let notice = model.notice {
                Section {
                    Text(notice).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let error = model.errorMessage {
                Section {
                    Text(error).font(.footnote).foregroundStyle(.orange)
                }
            }
            if let info = model.info, !info.available, !model.busy {
                Section {
                    Text(info.detail.isEmpty ? "未检测到应用。请确认已安装并至少打开登录过一次，然后重新检测。" : info.detail)
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("\(title) 液态玻璃")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: appID) {
            await model.load(appID: appID)
        }
    }
}

struct WeiboLiquidGlassView: View {
    var body: some View {
        ExtraLiquidGlassPage(
            appID: "weibo",
            title: "微博",
            icon: "eye.fill",
            tint: .orange,
            footer: "开启或关闭前请先从后台彻底退出微博；重新打开微博后查看效果。"
        )
    }
}

struct TaobaoLiquidGlassView: View {
    var body: some View {
        ExtraLiquidGlassPage(
            appID: "taobao",
            title: "淘宝",
            icon: "bag.fill",
            tint: .red,
            footer: "开启或关闭前请先从后台彻底退出淘宝；重新打开淘宝后查看效果。"
        )
    }
}

struct XiaohongshuLiquidGlassView: View {
    var body: some View {
        ExtraLiquidGlassPage(
            appID: "xhs",
            title: "小红书",
            icon: "book.fill",
            tint: .pink,
            footer: "开启或关闭前请先从后台彻底退出小红书；重新打开小红书后查看效果。官方小红书首页/底栏液态玻璃需 iOS 27.1 及以上，低于该版本时此开关不可用。"
        )
    }
}
