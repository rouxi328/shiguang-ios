import SwiftUI
import UniformTypeIdentifiers
import UIKit

// MARK: - 播放设置（播放器内 & 首页「开始播放」前共用）

struct PlayerSettingsView: View {
    @ObservedObject var store: AppStore
    @ObservedObject var engine: PlayerEngine
    var onResetConfirm: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var showFlashPicker = false
    @State private var showResetAlert = false

    private var uniqueLineCount: Int { store.enabledUniqueTextLines().count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("翻页方式", selection: $store.settings.mode) {
                        Text("自动轮播").tag("auto")
                        Text("手动翻页").tag("manual")
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))

                    if store.settings.mode == "auto" {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("自动翻页间隔")
                                Spacer()
                                Text(sgIntervalLabel(store.settings.interval))
                                    .foregroundColor(.secondary)
                            }
                            Slider(value: $store.settings.interval, in: 1...30, step: 0.5)
                        }
                        Text("自动模式下，每隔设定时间无过渡硬切到下一张。")
                            .font(.footnote).foregroundColor(.secondary)
                    } else {
                        Text("手动模式：点击底部中间按钮翻到下一张，不会自动跳页。")
                            .font(.footnote).foregroundColor(.secondary)
                    }
                } header: {
                    Text("翻页方式")
                }

                Section {
                    Picker("照片适配", selection: $store.settings.fitMode) {
                        Text("铺满全屏").tag("cover")
                        Text("完整显示").tag("contain")
                    }
                    .pickerStyle(.segmented)
                    Text("铺满全屏：照片填满屏幕、不留黑边；完整显示：保留整张照片比例，空白处为黑色背景。")
                        .font(.footnote).foregroundColor(.secondary)
                } header: {
                    Text("照片画面")
                }

                Section {
                    Stepper(value: $store.settings.numberMin, in: 1...store.settings.numberMax) {
                        Text("随机数字最小值：\(store.settings.numberMin)")
                    }
                    Stepper(value: $store.settings.numberMax, in: store.settings.numberMin...9999) {
                        Text("随机数字最大值：\(store.settings.numberMax)")
                    }
                    Text("每张照片在左上角显示一个独立随机整数，默认 1–20。")
                        .font(.footnote).foregroundColor(.secondary)
                } header: {
                    Text("左上角随机数字")
                }

                Section {
                    Toggle("显示 TXT 文案", isOn: $store.settings.txtEnabled)
                    NavigationLink {
                        TextFilesView(store: store)
                    } label: {
                        HStack {
                            Text("文案文件")
                            Spacer()
                            Text("\(store.enabledTextFileCount()) 个启用 · \(uniqueLineCount) 条")
                                .foregroundColor(.secondary)
                                .font(.footnote)
                        }
                    }
                    Text("每行一条文案，显示在照片上方独立一行、不遮挡照片；同一行不会重复使用，所有行用完后本轮自动停止显示文案，重新开始播放或洗牌后恢复。")
                        .font(.footnote).foregroundColor(.secondary)
                } header: {
                    Text("TXT 文案（每行只配一张照片）")
                }

                Section {
                    Toggle("播放背景音乐", isOn: $store.settings.musicEnabled)
                        .disabled(store.musicTracks.isEmpty)
                    NavigationLink {
                        MusicManageView(store: store)
                    } label: {
                        HStack {
                            Text("音乐文件")
                            Spacer()
                            Text("\(store.musicTracks.count) 首")
                                .foregroundColor(.secondary)
                                .font(.footnote)
                        }
                    }
                    Text("按添加顺序单曲循环并自动接下一首；多首时顺序循环。关闭开关或播放器内点音乐标签可随时暂停。")
                        .font(.footnote).foregroundColor(.secondary)
                } header: {
                    Text("背景音乐（MP3）")
                }

                Section {
                    Toggle("翻页时闪回小画面", isOn: $store.settings.flashEnabled)
                        .disabled(store.settings.flashAssetId == nil)
                    Button {
                        showFlashPicker = true
                    } label: {
                        HStack {
                            Text("选择闪回照片")
                            Spacer()
                            Text(flashPickerLabel)
                                .foregroundColor(.secondary)
                                .font(.footnote)
                                .lineLimit(1)
                        }
                    }
                    if store.settings.flashEnabled {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("闪回时长")
                                Spacer()
                                Text("\(store.settings.flashDurationMs) 毫秒")
                                    .foregroundColor(.secondary)
                            }
                            Slider(value: Binding(get: { Double(store.settings.flashDurationMs) }, set: { store.settings.flashDurationMs = Int($0) }), in: 60...300, step: 10)
                        }
                    }
                    Text("关闭时零间隙直接切到下一张（默认关闭）；开启后每次翻页先闪现一张指定照片，再硬切到下一张。")
                        .font(.footnote).foregroundColor(.secondary)
                } header: {
                    Text("翻页闪回")
                }

                Section {
                    Button {
                        engine.resetTextProgress(store: store)
                    } label: {
                        Label("文案重新洗牌", systemImage: "shuffle")
                    }
                } header: {
                    Text("重新开始")
                } footer: {
                    Text("清空本轮已用文案记录，让全部文案重新参与配对（不会重复使用同一行直到再次用完）。")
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
            }
            .navigationTitle("播放设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showFlashPicker) {
                AssetPickerView(
                    store: store,
                    mode: .single,
                    initiallySelected: store.settings.flashAssetId.map { [$0] } ?? [],
                    onDone: { ids in
                        showFlashPicker = false
                        if let id = ids.first {
                            store.setFlashAsset(id, enable: true)
                            engine.toast("已设置闪回照片并开启翻页闪回")
                        }
                    },
                    onCancel: { showFlashPicker = false }
                )
            }
            .alert("确定一键重构记忆？", isPresented: $showResetAlert) {
                Button("清空并重置", role: .destructive) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                        onResetConfirm?()
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将停止播放，并清空已导入的音乐与 TXT 文案、自选照片、播放设置、播放进度和本轮文案记录，恢复初始状态（不会删除系统相册里的照片）。")
            }
        }
    }

    private var flashPickerLabel: String {
        if let ref = store.flashRef {
            return "已选 \(ref.width)×\(ref.height)" + (store.settings.flashEnabled ? " · 已开启" : " · 未开启")
        }
        return "未选择"
    }
}

// MARK: - TXT 文案管理

struct TextFilesView: View {
    @ObservedObject var store: AppStore
    @State private var showImporter = false
    @State private var importerError: String? = nil

    var body: some View {
        List {
            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("导入 TXT 文案文件", systemImage: "doc.badge.plus")
                }
            } footer: {
                Text("每行一条文案，空行忽略，同一文件内重复行自动去重；支持 UTF-8 与 GB18030 编码。导入后保存在 App 内部，不需要联网。")
            }

            if store.textFiles.isEmpty {
                Section {
                    Text("还没有 TXT 文案。可以导入多个文件，每个文件可单独开关。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } else {
                Section {
                    ForEach(store.textFiles) { file in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(file.name)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                Text("\(file.lines.count) 条 · \(sgFormatBytes(file.size))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text(file.lines.prefix(2).joined(separator: "  /  "))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Toggle("", isOn: Binding(get: { file.enabled }, set: { _ in store.toggleTextFile(file.id) }))
                                .labelsHidden()
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { store.textFiles[$0].id }
                        ids.forEach { store.deleteTextFile($0) }
                    }
                } header: {
                    Text("已导入 \(store.textFiles.count) 个文件 · 当前启用 \(store.enabledUniqueTextLines().count) 条不重复文案")
                } footer: {
                    Text("关闭某个文件的开关后，该文件内所有行暂不参与配对；左滑可删除文件。播放中修改立即生效。")
                }
            }
        }
        .navigationTitle("TXT 文案")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showImporter = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("导入 TXT 文案")
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.plainText], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                store.importTextFiles(urls: urls)
            case .failure(let error):
                importerError = error.localizedDescription
            }
        }
        .alert("导入失败", isPresented: Binding(get: { importerError != nil }, set: { if !$0 { importerError = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(importerError ?? "")
        }
    }
}

// MARK: - 音乐管理

struct MusicManageView: View {
    @ObservedObject var store: AppStore
    @State private var showImporter = false
    @State private var importerError: String? = nil

    var body: some View {
        List {
            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("添加音乐文件", systemImage: "music.note.list")
                }
            } footer: {
                Text("支持 MP3、M4A、AAC、WAV、FLAC、AIFF。文件会复制到 App 内部目录，原文件在「文件」里删除后仍可播放；播放顺序即下方列表顺序。")
            }

            if store.musicTracks.isEmpty {
                Section {
                    Text("还没有添加音乐。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } else {
                Section {
                    ForEach(store.musicTracks) { track in
                        HStack(spacing: 10) {
                            Image(systemName: "music.note")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.accentColor)
                                .frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.name)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                Text(sgFormatBytes(track.size))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                store.deleteMusic(track)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 14, weight: .medium))
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("移除 \(track.name)")
                        }
                    }
                    .onDelete { offsets in
                        let tracks = offsets.map { store.musicTracks[$0] }
                        tracks.forEach { store.deleteMusic($0) }
                    }
                } header: {
                    Text("共 \(store.musicTracks.count) 首 · 合计 \(sgFormatBytes(store.musicTracks.reduce(0) { $0 + $1.size }))")
                } footer: {
                    Text("删除或新增音乐时，正在播放的音乐会自动切换；左滑也可删除。")
                }
            }
        }
        .navigationTitle("背景音乐")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showImporter = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加音乐")
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                store.importMusicFiles(urls: urls)
            case .failure(let error):
                importerError = error.localizedDescription
            }
        }
        .alert("添加失败", isPresented: Binding(get: { importerError != nil }, set: { if !$0 { importerError = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(importerError ?? "")
        }
    }
}
