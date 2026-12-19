import Foundation
import UIKit

// MARK: - 设置

struct AppSettings: Codable, Equatable {
    var mode: String = "auto"            // auto | manual
    var fitMode: String = "cover"        // cover | contain
    var interval: Double = 3.0           // 1...30 秒
    var numberMin: Int = 1
    var numberMax: Int = 20
    var txtEnabled: Bool = true
    var musicEnabled: Bool = true
    var flashEnabled: Bool = false
    var flashDurationMs: Int = 120       // 60...300
    var flashAssetId: String? = nil
    var poolMode: String = "albums"      // albums | picks
    var albumIds: [String] = []
    var pickIds: [String] = []

    enum CodingKeys: String, CodingKey {
        case mode, fitMode, interval, numberMin, numberMax
        case txtEnabled, musicEnabled, flashEnabled, flashDurationMs, flashAssetId
        case poolMode, albumIds, pickIds
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let m = (try? c.decode(String.self, forKey: .mode)) ?? "auto"
        mode = (m == "manual") ? "manual" : "auto"
        let f = (try? c.decode(String.self, forKey: .fitMode)) ?? "cover"
        fitMode = (f == "contain") ? "contain" : "cover"
        let iv = (try? c.decode(Double.self, forKey: .interval)) ?? 3.0
        interval = min(30.0, max(1.0, iv))
        var lo = min(9999, max(1, (try? c.decode(Int.self, forKey: .numberMin)) ?? 1))
        var hi = min(9999, max(1, (try? c.decode(Int.self, forKey: .numberMax)) ?? 20))
        if lo > hi { swap(&lo, &hi) }
        numberMin = lo
        numberMax = hi
        txtEnabled = (try? c.decode(Bool.self, forKey: .txtEnabled)) ?? true
        musicEnabled = (try? c.decode(Bool.self, forKey: .musicEnabled)) ?? true
        flashEnabled = (try? c.decode(Bool.self, forKey: .flashEnabled)) ?? false
        let fd = (try? c.decode(Int.self, forKey: .flashDurationMs)) ?? 120
        flashDurationMs = min(300, max(60, fd))
        flashAssetId = try? c.decode(String.self, forKey: .flashAssetId)
        let pm = (try? c.decode(String.self, forKey: .poolMode)) ?? "albums"
        poolMode = (pm == "picks") ? "picks" : "albums"
        albumIds = (try? c.decode([String].self, forKey: .albumIds)) ?? []
        pickIds = (try? c.decode([String].self, forKey: .pickIds)) ?? []
    }
}

// MARK: - 文案 / 音乐 / 照片引用

struct TextFile: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var lines: [String]
    var enabled: Bool = true
    var size: Int = 0
    var createdAt: Date = Date()
}

struct MusicTrack: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var fileName: String
    var size: Int = 0
    var createdAt: Date = Date()
}

struct PhotoRef: Codable, Hashable, Identifiable {
    var id: String
    var width: Int
    var height: Int
    var creationDate: Date?

    var aspectRatio: CGFloat {
        guard width > 0, height > 0 else { return 3.0 / 4.0 }
        return CGFloat(width) / CGFloat(height)
    }
}

struct AlbumInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let count: Int
    let coverId: String?
    let isAll: Bool
}

struct PlayerEntry {
    let ref: PhotoRef
    let number: Int
    let caption: String?
}

// MARK: - 小工具

func sgFormatBytes(_ bytes: Int) -> String {
    if bytes < 1024 { return "\(bytes) B" }
    let kb = Double(bytes) / 1024.0
    if kb < 1024 { return String(format: "%.0f KB", kb) }
    let mb = kb / 1024.0
    if mb < 1024 { return String(format: "%.1f MB", mb) }
    return String(format: "%.2f GB", mb / 1024.0)
}

func sgIntervalLabel(_ seconds: Double) -> String {
    let rounded = (seconds * 10).rounded() / 10
    if abs(rounded - rounded.rounded()) < 0.01 {
        return "\(Int(rounded.rounded())) 秒"
    }
    return String(format: "%.1f 秒", rounded)
}
