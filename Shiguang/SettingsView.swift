import SwiftUI
import Photos

struct SettingsView: View {
    @ObservedObject var store: AppStore
    let onResetConfirmed: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showResetAlert = false
    @State private var showPlayerSettings = false
    @State private var refreshNotice: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("照片访问权限")
                        Spacer()
                        Text(authText)
                            .foregroundColor(authColor)
                            .font(.system(size: 14, weight: .medium))
                    }
                    switch store.authStatus {
                    case .notDetermined:
                        Button("允许访问照片") { store.requestAccessAndLoad() }
                    case .denied, .restricted:
                        Button("去系统设置开启照片访问") { store.openSystemSettings() }
                    case .limited:
                        Button("去系统设置改为「所有照片」") { store.openSystemSettings() }
                    case .authorized:
                        EmptyView()
                    @unknown default:
                        EmptyView()
                    }
                    Button {
                        store.refreshLibrary()
                        refreshNotice = "已重新读取系统相册并清理失效引用：当前可见 \(store.albums.count) 个相册。"
                    } label: {
                        Label("重新读取相册并清理失效引用", systemImage: "arrow.clockwise")
                    }
                    if let note = refreshNotice {
                        Text(note)
                            .font(.footnote)
                            .foregroundColor(.green)
                    }
                } header: {
                    Text("照片")
                } footer: {
                    Text("「拾光」只读取系统相册里的照片用于本机全屏播放，不复制、不压缩、不上传，也不会修改相册。")
                }

                Section {
                    Button {
                        showPlayerSettings = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "slider.horizontal.3")
                                .foregroundColor(.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("播放设置")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundColor(.primary)
                                Text(preferenceSummary)
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color(.tertiaryLabel))
                        }
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text("播放")
                } footer: {
                    Text("包括翻页方式、自动翻页间隔、画面适配、左上角随机数字范围、TXT 文案、背景音乐和翻页闪回。首页修改后，下次开始播放即生效。")
                }

                Section {
                    statRow("TXT 文案", txtSummary)
                    statRow("背景音乐", musicSummary)
                    statRow("播放范围", scopeSummary)
                    statRow("随机数字", "\(store.settings.numberMin)–\(store.settings.numberMax)")
                    statRow("闪回照片", flashSummary)
                } header: {
                    Text("已保存的数据")
                } footer: {
                    Text("TXT 文案与音乐保存在 App 内部目录；自选照片、相册和闪回照片只保存系统相册引用，不额外占用照片存储空间。")
                }

                Section {
                    Button(role: .destructive) {
                        showResetAlert = true
                    } label: {
                        Label("一键重构记忆", systemImage: "arrow.counterclockwise.circle")
                    }
                } header: {
                    Text("重置")
                } footer: {
                    Text("停止播放，并清空已导入的音乐与 TXT 文案、自选照片、播放设置、播放进度和本轮文案记录，恢复初始状态；不会删除系统相册里的照片。")
                }

                Section {
                    statRow("版本", "1.0 原生版")
                    Text("拾光在本机读取照片、文案并播放音乐，不上传任何内容，也不需要网络。")
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } header: {
                    Text("关于")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("确定一键重置？", isPresented: $showResetAlert) {
                Button("清空并重置", role: .destructive) { onResetConfirmed() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将停止播放，并清空已导入的音乐与 TXT 文案、自选照片、播放设置、播放进度和本轮文案记录，恢复初始状态（不会删除系统相册里的照片）。")
            }
            .sheet(isPresented: $showPlayerSettings) {
                PlayerSettingsView(store: store, engine: store.engine, onResetConfirm: {
                    onResetConfirmed()
                })
            }
        }
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
            Spacer(minLength: 12)
            Text(value)
                .foregroundColor(.secondary)
                .font(.system(size: 13.5))
                .multilineTextAlignment(.trailing)
        }
    }

    private var authText: String {
        switch store.authStatus {
        case .authorized: return "所有照片"
        case .limited: return "受限访问"
        case .denied: return "已拒绝"
        case .restricted: return "受限制"
        case .notDetermined: return "尚未选择"
        @unknown default: return "未知"
        }
    }

    private var authColor: Color {
        switch store.authStatus {
        case .authorized: return .green
        case .limited: return .orange
        case .denied, .restricted: return .red
        default: return .secondary
        }
    }

    private var preferenceSummary: String {
        let s = store.settings
        let mode = s.mode == "auto" ? "自动 \(sgIntervalLabel(s.interval))" : "手动翻页"
        let fit = s.fitMode == "contain" ? "完整显示" : "铺满全屏"
        let flash = s.flashEnabled ? "闪回开" : "闪回关"
        return "\(mode) · \(fit) · \(s.txtEnabled ? "文案开" : "文案关") · \(s.musicEnabled ? "音乐开" : "音乐关") · \(flash)"
    }

    private var txtSummary: String {
        if store.textFiles.isEmpty { return "未添加" }
        return "\(store.textFiles.count) 个文件 · \(store.enabledUniqueTextLines().count) 条启用"
    }

    private var musicSummary: String {
        if store.musicTracks.isEmpty { return "未添加" }
        let bytes = store.musicTracks.reduce(0) { $0 + $1.size }
        return "\(store.musicTracks.count) 首 · \(sgFormatBytes(bytes))"
    }

    private var scopeSummary: String {
        if store.settings.poolMode == "picks" {
            return "自选照片 \(store.pickCount) 张（固定顺序）"
        }
        if store.settings.albumIds.isEmpty { return "尚未选择相册" }
        return "相册 \(store.settings.albumIds.count) 个"
    }

    private var flashSummary: String {
        if store.settings.flashAssetId == nil { return "未选择" }
        return store.settings.flashEnabled ? "已开启 · \(store.settings.flashDurationMs) 毫秒" : "已选择 · 未开启"
    }
}
