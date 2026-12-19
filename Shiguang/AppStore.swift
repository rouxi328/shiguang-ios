import Foundation
import Combine
import Photos
import UIKit
import CoreFoundation

struct PoolSummary {
    var count: Int
    var albumCount: Int
    var emptyAlbums: Int
    var coverIds: [String]
    var isPicks: Bool
}

final class AppStore: ObservableObject {
    let library = PhotoLibrary.shared
    let engine = PlayerEngine()

    @Published var settings: AppSettings {
        didSet {
            persistSettings()
            engine.applySettings(store: self)
        }
    }
    @Published var authStatus: PHAuthorizationStatus
    @Published var albums: [AlbumInfo] = []
    @Published var textFiles: [TextFile] = []
    @Published var musicTracks: [MusicTrack] = []
    @Published var pickCount: Int = 0
    @Published var flashRef: PhotoRef? = nil
    @Published var isPlayerPresented: Bool = false
    @Published var selectedTab: Int = 0
    @Published var settingsScrollTarget: String? = nil
    @Published var toastMessage: String? = nil

    private let defaultsKey = "shiguang.native.settings.v1"
    let baseDir: URL
    let musicDir: URL
    private var toastWork: DispatchWorkItem?

    init() {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let base = appSupport.appendingPathComponent("Shiguang", isDirectory: true)
        let music = base.appendingPathComponent("Music", isDirectory: true)
        try? fm.createDirectory(at: music, withIntermediateDirectories: true)
        baseDir = base
        musicDir = music

        var loaded = AppSettings()
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            loaded = decoded
        }
        settings = loaded
        authStatus = PhotoLibrary.shared.authorizationStatus()
        loadTexts()
        loadMusic()
        validateReferences()
    }

    // MARK: - 设置持久化

    private func persistSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    // MARK: - 提示

    func showToast(_ text: String) {
        toastMessage = text
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.toastMessage = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }

    func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    // MARK: - 相册访问与对账

    func requestAccessAndLoad() {
        library.requestAuthorization { [weak self] status in
            guard let self = self else { return }
            self.authStatus = status
            if status == .authorized || status == .limited {
                self.refreshLibrary()
            }
        }
    }

    func refreshLibrary() {
        let status = library.authorizationStatus()
        authStatus = status
        guard status == .authorized || status == .limited else {
            albums = []
            return
        }
        let infos = library.fetchAlbumInfos()
        albums = infos
        validateReferences()
    }

    /// 以系统相册为准对账：清理被删除的相册/自选/闪回照片引用，防止“显示 0 张/空引用”
    func validateReferences() {
        // 尚未获得相册授权时不去“对账”，避免把用户之前保存的自选/闪回引用误清空
        guard authStatus == .authorized || authStatus == .limited else {
            pickCount = settings.pickIds.count
            return
        }
        var s = settings
        var changed = false

        let validAlbumIds = Set(albums.map { $0.id })
        if albums.count > 0 {
            let filtered = s.albumIds.filter { validAlbumIds.contains($0) }
            if filtered.count != s.albumIds.count {
                s.albumIds = filtered
                changed = true
            }
        }

        let validPicks = library.fetchRefs(ids: s.pickIds)
        if validPicks.count != s.pickIds.count {
            s.pickIds = validPicks.map { $0.id }
            changed = true
        }
        pickCount = validPicks.count

        if let fid = s.flashAssetId {
            if let r = library.ref(id: fid) {
                flashRef = r
            } else {
                s.flashAssetId = nil
                s.flashEnabled = false
                flashRef = nil
                changed = true
            }
        } else {
            flashRef = nil
            if s.flashEnabled {
                s.flashEnabled = false
                changed = true
            }
        }
        if changed { settings = s }
    }

    // MARK: - 播放范围

    func poolSummary() -> PoolSummary {
        if settings.poolMode == "picks" {
            let covers = library.fetchRefs(ids: Array(settings.pickIds.prefix(3))).map { $0.id }
            return PoolSummary(count: pickCount, albumCount: 0, emptyAlbums: 0, coverIds: covers, isPicks: true)
        }
        let selected = albums.filter { settings.albumIds.contains($0.id) }
        // 「全部照片」已包含其它相册，选中它时不再重复累加，保证显示数量与实际去重后的播放池一致
        let count: Int
        if let all = selected.first(where: { $0.isAll }) {
            count = all.count
        } else {
            count = selected.reduce(0) { $0 + $1.count }
        }
        let covers = Array(selected.compactMap { $0.coverId }.prefix(3))
        let empty = selected.filter { $0.count == 0 }.count
        return PoolSummary(count: count, albumCount: selected.count, emptyAlbums: empty, coverIds: covers, isPicks: false)
    }

    func resolvePool() -> [PhotoRef] {
        if settings.poolMode == "picks" {
            return library.fetchRefs(ids: settings.pickIds)
        }
        return library.fetchRefs(albumIds: settings.albumIds)
    }

    func toggleAlbumSelection(_ id: String) {
        var s = settings
        s.poolMode = "albums"
        if let idx = s.albumIds.firstIndex(of: id) {
            s.albumIds.remove(at: idx)
        } else {
            s.albumIds.append(id)
        }
        settings = s
    }

    func playSingleAlbum(_ id: String) {
        var s = settings
        s.poolMode = "albums"
        s.albumIds = [id]
        settings = s
    }

    func selectPicksMode() {
        guard pickCount > 0 else { return }
        var s = settings
        s.poolMode = "picks"
        settings = s
    }

    func setPicks(_ ids: [String]) {
        var seen = Set<String>()
        let unique = ids.filter { seen.insert($0).inserted }
        var s = settings
        s.pickIds = unique
        s.poolMode = "picks"
        settings = s
        pickCount = library.fetchRefs(ids: unique).count
    }

    func setFlashAsset(_ id: String, enable: Bool) {
        guard let r = library.ref(id: id) else { return }
        var s = settings
        s.flashAssetId = id
        if enable { s.flashEnabled = true }
        flashRef = r
        settings = s
    }

    // MARK: - 开始播放

    func startPlayback() {
        guard poolSummary().count > 0 else {
            showToast("还没有可播放的照片，请先选择相册或自选照片")
            return
        }
        refreshLibrary()
        engine.start(store: self)
        if engine.isActive {
            isPlayerPresented = true
        }
    }

    // MARK: - TXT 文案

    private var textsURL: URL { baseDir.appendingPathComponent("texts.json") }

    private func loadTexts() {
        if let data = try? Data(contentsOf: textsURL),
           let list = try? JSONDecoder().decode([TextFile].self, from: data) {
            textFiles = list.sorted { $0.createdAt < $1.createdAt }
        }
    }

    private func saveTexts() {
        if let data = try? JSONEncoder().encode(textFiles) {
            try? data.write(to: textsURL, options: .atomic)
        }
    }

    func enabledUniqueTextLines() -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for file in textFiles where file.enabled {
            for line in file.lines where seen.insert(line).inserted {
                out.append(line)
            }
        }
        return out
    }

    func enabledTextFileCount() -> Int {
        textFiles.filter { $0.enabled }.count
    }

    func importTextFiles(urls: [URL]) {
        var added = 0
        var skipped = 0
        var totalLines = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { skipped += 1; continue }
            let text = AppStore.decodeText(data)
            let lines = AppStore.parseLines(text)
            if lines.isEmpty { skipped += 1; continue }
            let name = url.lastPathComponent.isEmpty ? "文案.txt" : url.lastPathComponent
            if textFiles.contains(where: { $0.name == name && $0.lines == lines }) {
                skipped += 1
                continue
            }
            textFiles.append(TextFile(name: name, lines: lines, enabled: true, size: data.count, createdAt: Date()))
            added += 1
            totalLines += lines.count
        }
        if added > 0 {
            saveTexts()
            engine.textOptionsChanged(store: self)
            showToast("已导入 \(added) 个 TXT，共 \(totalLines) 条文案" + (skipped > 0 ? "（跳过 \(skipped) 个）" : ""))
        } else {
            showToast("没有读取到可用文案（空文件或已导入过）")
        }
    }

    func toggleTextFile(_ id: UUID) {
        guard let idx = textFiles.firstIndex(where: { $0.id == id }) else { return }
        textFiles[idx].enabled.toggle()
        saveTexts()
        engine.textOptionsChanged(store: self)
    }

    func deleteTextFile(_ id: UUID) {
        textFiles.removeAll { $0.id == id }
        saveTexts()
        engine.textOptionsChanged(store: self)
        showToast("已移除文案文件")
    }

    static func decodeText(_ data: Data) -> String {
        if let s = String(data: data, encoding: .utf8) { return s }
        let cfEnc = CFStringEncodings.GB_18030_2000
        let nsEnc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cfEnc.rawValue))
        if let s = String(data: data, encoding: String.Encoding(rawValue: nsEnc)) { return s }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func parseLines(_ text: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        let cleaned = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        for raw in cleaned.components(separatedBy: .newlines) {
            let line = raw.replacingOccurrences(of: "\u{0000}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || seen.contains(line) { continue }
            seen.insert(line)
            out.append(line)
        }
        return out
    }

    // MARK: - 音乐

    private var musicJSONURL: URL { baseDir.appendingPathComponent("music.json") }

    private func loadMusic() {
        if let data = try? Data(contentsOf: musicJSONURL),
           let list = try? JSONDecoder().decode([MusicTrack].self, from: data) {
            musicTracks = list.filter { FileManager.default.fileExists(atPath: musicURL(for: $0).path) }
                .sorted { $0.createdAt < $1.createdAt }
        }
    }

    private func saveMusic() {
        if let data = try? JSONEncoder().encode(musicTracks) {
            try? data.write(to: musicJSONURL, options: .atomic)
        }
    }

    func musicURL(for track: MusicTrack) -> URL {
        musicDir.appendingPathComponent(track.fileName)
    }

    func importMusicFiles(urls: [URL]) {
        let fm = FileManager.default
        let allowedExts: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "aiff", "aif"]
        var added = 0
        var skipped = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.lowercased()
            if !ext.isEmpty && !allowedExts.contains(ext) { skipped += 1; continue }
            let name = url.lastPathComponent.isEmpty ? "音乐.mp3" : url.lastPathComponent
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
            if musicTracks.contains(where: { $0.name == name && $0.size == size }) {
                skipped += 1
                continue
            }
            let destName = UUID().uuidString + "." + (ext.isEmpty ? "mp3" : ext)
            let dest = musicDir.appendingPathComponent(destName)
            do {
                try fm.copyItem(at: url, to: dest)
                musicTracks.append(MusicTrack(name: name, fileName: destName, size: size, createdAt: Date()))
                added += 1
            } catch {
                skipped += 1
            }
        }
        if added > 0 {
            saveMusic()
            engine.updateMusic(store: self)
            showToast("已添加 \(added) 首音乐" + (skipped > 0 ? "（跳过 \(skipped) 个）" : ""))
        } else {
            showToast("没有可添加的音乐（重复或格式不支持）")
        }
    }

    func deleteMusic(_ track: MusicTrack) {
        try? FileManager.default.removeItem(at: musicURL(for: track))
        musicTracks.removeAll { $0.id == track.id }
        saveMusic()
        engine.updateMusic(store: self)
        showToast("已移除音乐「\(track.name)」")
    }

    // MARK: - 一键重置

    func resetAllData() {
        engine.stop()
        isPlayerPresented = false

        for t in musicTracks {
            try? FileManager.default.removeItem(at: musicURL(for: t))
        }
        try? FileManager.default.removeItem(at: musicJSONURL)
        try? FileManager.default.removeItem(at: textsURL)

        musicTracks = []
        textFiles = []
        pickCount = 0
        flashRef = nil
        settings = AppSettings()
        validateReferences()
        showToast("已清空全部数据与设置，恢复到初始状态")
    }
}
