//
//  WCStyleTool.swift
//  微信界面风格开关（双通道：hotd0g 新通道 / worse_query 兼容通道）
//
//  仅在本机改写微信 mmexpt 实验缓存，不注入、不重签微信。
//

import SwiftUI

// MARK: - 功能清单模型（对应 WCLabFeatures.json）

private struct WCFeatureKey: Decodable {
    let key: String
    let value: String
}

private struct WCFeature: Decodable, Identifiable {
    let id: String
    let title: String
    let desc: String?
    let category: String
    let keys: [WCFeatureKey]
}

private struct WCCategory: Decodable, Identifiable {
    let id: String
    let title: String
}

private struct WCFeatureFile: Decodable {
    let categories: [WCCategory]
    let features: [WCFeature]
}

// MARK: - 原始状态快照（关闭时还原）

private struct WCSnapshot: Codable {
    var existed: Bool
    var exptId: String?
    var itemBase64: String?
}

@MainActor
private final class WCStyleModel: ObservableObject {
    @Published var categories: [WCCategory] = []
    @Published var features: [WCFeature] = []
    @Published var dirs: [String] = []
    @Published var enabled: [String: Bool] = [:]
    @Published var channel: Int = WCStyleBridge.selectedChannel()
    @Published var lockAfterWrite: Bool = true
    @Published var busy = false
    @Published var statusText = ""
    @Published var notice: String?

    init() {
        loadFeatures()
    }

    private func loadFeatures() {
        guard let url = Bundle.main.url(forResource: "WCLabFeatures", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(WCFeatureFile.self, from: data) else {
            notice = "功能清单读取失败。"
            return
        }
        categories = file.categories
        features = file.features
    }

    func features(in category: String) -> [WCFeature] {
        features.filter { $0.category == category }
    }

    func setChannel(_ value: Int) {
        channel = value
        WCStyleBridge.setChannel(value)
    }

    // MARK: 目录扫描与状态回读

    func rescan() async {
        guard !busy else { return }
        busy = true
        statusText = "正在定位微信数据…"
        notice = nil

        let found = await Task.detached { () -> [String] in
            WCStyleBridge.findExperimentDirs()
        }.value
        dirs = found

        if found.isEmpty {
            notice = "未找到微信实验目录。请确认本机已安装微信并至少打开过一次，然后重新扫描。"
            enabled = [:]
            busy = false
            statusText = ""
            return
        }

        statusText = "正在读取当前状态…"
        let feats = features
        let states = await Task.detached { () -> [String: Bool] in
            var result: [String: Bool] = [:]
            for feature in feats {
                var allMatch = true
                for dir in found {
                    for kv in feature.keys {
                        let state = WCStyleBridge.state(forKey: kv.key, inDirectory: dir)
                        let current = state["value"] as? String ?? ""
                        if current != kv.value { allMatch = false }
                    }
                }
                result[feature.id] = allMatch
            }
            return result
        }.value
        enabled = states
        busy = false
        statusText = ""
    }

    // MARK: 开关写入

    func toggle(_ feature: WCFeature, on: Bool) async {
        guard !busy else { return }
        guard !dirs.isEmpty else {
            notice = "尚未定位到微信目录，无法写入。"
            return
        }

        busy = true
        statusText = on ? "正在写入…" : "正在还原…"
        notice = nil

        let previous = enabled[feature.id] ?? false
        enabled[feature.id] = on

        let targetDirs = dirs
        let shouldLock = lockAfterWrite

        let outcome = await Task.detached { () -> (succeeded: Int, failure: String?) in
            var succeeded = 0
            var firstFailure: String?

            for dir in targetDirs {
                let grant = WCStyleBridge.grant(dir)
                defer { if grant >= 0 { WCStyleBridge.release(grant) } }

                // 带不可变锁时缓存文件无法打开写，先解锁。
                WCStyleBridge.setCacheLocked(dir, locked: false)

                var dirOK = true
                var lastLog = ""

                for kv in feature.keys {
                    if on {
                        Self.saveSnapshotIfNeeded(dir: dir, key: kv.key)
                        let r = WCStyleBridge.write(key: kv.key, value: kv.value, inDirectory: dir)
                        if (r["ok"] as? Bool) != true {
                            dirOK = false
                            lastLog = r["log"] as? String ?? "写入失败"
                            break
                        }
                    } else {
                        if let snapshot = Self.loadSnapshot(dir: dir, key: kv.key) {
                            let r = WCStyleBridge.restore(
                                key: kv.key,
                                exptId: snapshot.exptId,
                                itemBase64: snapshot.itemBase64,
                                inDirectory: dir
                            )
                            if (r["ok"] as? Bool) == true {
                                Self.clearSnapshot(dir: dir, key: kv.key)
                            } else {
                                dirOK = false
                                lastLog = r["log"] as? String ?? "还原失败"
                                break
                            }
                        } else {
                            let r = WCStyleBridge.restore(
                                key: kv.key,
                                exptId: nil,
                                itemBase64: nil,
                                inDirectory: dir
                            )
                            if (r["ok"] as? Bool) != true {
                                dirOK = false
                                lastLog = r["log"] as? String ?? "移除失败"
                                break
                            }
                        }
                    }
                }

                // 与原实现一致：仅在开启且用户要求时重新加锁，关闭后保持可写。
                if on && shouldLock {
                    WCStyleBridge.setCacheLocked(dir, locked: true)
                }

                if dirOK {
                    succeeded += 1
                } else if firstFailure == nil {
                    firstFailure = lastLog
                }
            }
            return (succeeded, firstFailure)
        }.value

        if let failure = outcome.failure {
            enabled[feature.id] = previous
            notice = failure
        } else {
            let running = await Task.detached { WCStyleBridge.isWeChatRunning() }.value
            let accountText = targetDirs.count > 1 ? "\(outcome.succeeded)/\(targetDirs.count) 个账号" : ""
            if on {
                notice = "已开启「\(feature.title)」\(accountText)。请从后台彻底关闭微信后重新打开。"
            } else {
                notice = "已关闭「\(feature.title)」\(accountText)。请从后台彻底关闭微信后重新打开。"
            }
            if running {
                let warning = " 检测到微信仍在运行，它可能用内存中的旧配置覆盖本次修改，请先强制退出微信。"
                if let current = notice {
                    notice = current + warning
                } else {
                    notice = warning
                }
            }
            await refreshAfterWrite()
        }

        busy = false
        statusText = ""
    }

    private func refreshAfterWrite() async {
        let found = dirs
        let feats = features
        let states = await Task.detached { () -> [String: Bool] in
            var result: [String: Bool] = [:]
            for feature in feats {
                var allMatch = true
                for dir in found {
                    for kv in feature.keys {
                        let state = WCStyleBridge.state(forKey: kv.key, inDirectory: dir)
                        let current = state["value"] as? String ?? ""
                        if current != kv.value { allMatch = false }
                    }
                }
                result[feature.id] = allMatch
            }
            return result
        }.value
        enabled = states
    }

    // MARK: 快照存取

    nonisolated private static func snapshotKey(dir: String, key: String) -> String {
        let raw = (dir + "|" + key).data(using: .utf8)?.base64EncodedString() ?? key
        return "wc.expt.snapshot." + raw
    }

    nonisolated fileprivate static func saveSnapshotIfNeeded(dir: String, key: String) {
        let defaults = UserDefaults.standard
        let sk = snapshotKey(dir: dir, key: key)
        guard defaults.data(forKey: sk) == nil else { return }

        let state = WCStyleBridge.state(forKey: key, inDirectory: dir)
        let snapshot = WCSnapshot(
            existed: (state["exists"] as? Bool) ?? false,
            exptId: (state["exptId"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            itemBase64: (state["item"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: sk)
        }
    }

    nonisolated fileprivate static func loadSnapshot(dir: String, key: String) -> WCSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: snapshotKey(dir: dir, key: key)),
              let snapshot = try? JSONDecoder().decode(WCSnapshot.self, from: data) else {
            return nil
        }
        return snapshot
    }

    nonisolated fileprivate static func clearSnapshot(dir: String, key: String) {
        UserDefaults.standard.removeObject(forKey: snapshotKey(dir: dir, key: key))
    }
}

// MARK: - 页面

struct WCStyleTool: View {
    @StateObject private var model = WCStyleModel()

    var body: some View {
        List {
            Section {
                Picker("写入通道", selection: Binding(
                    get: { model.channel },
                    set: { model.setChannel($0) }
                )) {
                    Text("新通道（免 App Group，推荐）").tag(0)
                    Text("兼容通道（App Group）").tag(1)
                }
                .pickerStyle(.menu)

                Toggle("写入后锁定缓存", isOn: $model.lockAfterWrite)
            } header: {
                Text("通道")
            } footer: {
                Text("默认使用新通道；若个别机型写入失败，可切换到兼容通道后重试，选中通道失败时会自动尝试另一条。")
            }

            Section {
                HStack {
                    Text("微信实验目录")
                    Spacer()
                    if model.dirs.isEmpty {
                        Text("未定位").foregroundStyle(.secondary)
                    } else {
                        Text("\(model.dirs.count) 个账号").foregroundStyle(.secondary)
                    }
                }

                Button {
                    Task { await model.rescan() }
                } label: {
                    Label("重新扫描微信", systemImage: "arrow.clockwise")
                }
                .disabled(model.busy)

                if model.busy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(model.statusText).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("写入前请从后台彻底关闭微信，完成后再重新打开；微信运行期间可能用内存中的旧实验表覆盖修改。")
            }

            if let notice = model.notice {
                Section {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if model.dirs.isEmpty && !model.busy {
                Section {
                    Text("未检测到可用的微信数据目录。请确认已安装正版微信、至少启动并登录过一次，再点“重新扫描微信”。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(model.categories) { category in
                let items = model.features(in: category.id)
                if !items.isEmpty {
                    Section {
                        ForEach(items) { feature in
                            Toggle(isOn: Binding(
                                get: { model.enabled[feature.id] ?? false },
                                set: { on in
                                    Task { await model.toggle(feature, on: on) }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(feature.title)
                                        .font(.body)
                                    if let desc = feature.desc, !desc.isEmpty {
                                        Text(desc)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .disabled(model.busy || model.dirs.isEmpty)
                        }
                    } header: {
                        Text(category.title)
                    }
                }
            }
        }
        .navigationTitle("微信风格")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model.dirs.isEmpty { await model.rescan() }
        }
    }
}
