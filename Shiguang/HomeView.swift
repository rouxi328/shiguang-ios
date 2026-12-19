import SwiftUI
import Photos

// MARK: - 首页

struct HomeView: View {
    @ObservedObject var store: AppStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSettings = false
    @State private var showAlbums = false
    @State private var showPicks = false

    private var summary: PoolSummary { store.poolSummary() }

    private var hasPhotoAccess: Bool {
        store.authStatus == .authorized || store.authStatus == .limited
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(spacing: 14) {
                        HeroCard()
                        poolCard
                        if !hasPhotoAccess || store.authStatus == .limited {
                            PhotoAccessCard(store: store)
                        }
                        quickGrid
                        howToCard
                        Color.clear.frame(height: 98)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
                .background(Color(.systemGroupedBackground).ignoresSafeArea())

                startBar
            }
            .navigationTitle("拾光")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .accessibilityLabel("设置")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(store: store, onResetConfirmed: {
                    showSettings = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                        store.resetAllData()
                    }
                })
            }
            .sheet(isPresented: $showAlbums) {
                AlbumsView(store: store, onStartPlayback: {
                    showAlbums = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        store.startPlayback()
                    }
                })
            }
            .fullScreenCover(isPresented: $showPicks) {
                AssetPickerView(
                    store: store,
                    mode: .picks,
                    initiallySelected: store.settings.pickIds,
                    onDone: { ids in
                        showPicks = false
                        store.setPicks(ids)
                        store.showToast("已保存自选照片 \(ids.count) 张，播放范围已切换到自选照片")
                    },
                    onCancel: { showPicks = false }
                )
            }
            .fullScreenCover(isPresented: $store.isPlayerPresented) {
                PlayerView(store: store, engine: store.engine)
            }
        }
        .onAppear {
            if store.authStatus == .notDetermined {
                store.requestAccessAndLoad()
            } else {
                store.refreshLibrary()
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                if store.authStatus == .notDetermined {
                    store.requestAccessAndLoad()
                } else {
                    store.refreshLibrary()
                }
            }
        }
        .overlay(alignment: .top) {
            if let toast = store.toastMessage {
                Text(toast)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Color.black.opacity(0.82)))
                    .padding(.horizontal, 24)
                    .padding(.top, 52)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
    }

    // MARK: 播放范围卡片

    private var poolCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("播放范围")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Text(summary.isPicks ? "自选照片" : "相册随机")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(summary.isPicks ? Color.accentColor : Color.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(.tertiarySystemFill)))
            }

            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(Color(.tertiarySystemFill))
                    if let cover = summary.coverIds.first {
                        ThumbnailImage(assetId: cover, targetSize: CGSize(width: 200, height: 200))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 26, weight: .regular))
                            .foregroundColor(.secondary)
                    }
                }
                .frame(width: 70, height: 70)

                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.count > 0 ? "\(summary.count) 张照片" : "还没有可播放的照片")
                        .font(.system(size: 20, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(scopeLine)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                    if summary.isPicks {
                        Text("固定顺序播放，不随机洗牌")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    if summary.emptyAlbums > 0 {
                        Text("有 \(summary.emptyAlbums) 个所选相册为空，已自动忽略")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.orange)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var scopeLine: String {
        if summary.isPicks {
            return summary.count > 0 ? "跨相册自选照片" : "点下方「自选照片」开始挑选"
        }
        if store.settings.albumIds.isEmpty {
            return "尚未选择相册，点下方「选择相册」开始"
        }
        return "已选 \(summary.albumCount) 个相册 · 自动随机洗牌播放"
    }

    // MARK: 快捷入口

    private var quickGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            Button {
                guard hasPhotoAccess else {
                    if store.authStatus == .notDetermined { store.requestAccessAndLoad() }
                    else { store.showToast("请先在上方允许访问照片") }
                    return
                }
                store.refreshLibrary()
                showAlbums = true
            } label: {
                actionLabel(icon: "photo.on.rectangle.angled", title: "选择相册",
                            detail: store.settings.albumIds.isEmpty ? "可多选相册" : "已选 \(store.settings.albumIds.count) 个相册",
                            tint: Color.accentColor)
            }
            .buttonStyle(.plain)

            Button {
                guard hasPhotoAccess else {
                    if store.authStatus == .notDetermined { store.requestAccessAndLoad() }
                    else { store.showToast("请先在上方允许访问照片") }
                    return
                }
                if store.albums.isEmpty { store.refreshLibrary() }
                showPicks = true
            } label: {
                actionLabel(icon: "checklist", title: "自选照片",
                            detail: store.pickCount > 0 ? "已选 \(store.pickCount) 张" : "跨相册按序多选",
                            tint: Color.accentColor)
            }
            .buttonStyle(.plain)

            NavigationLink {
                TextFilesView(store: store)
            } label: {
                actionLabel(icon: "text.alignleft", title: "TXT 文案",
                            detail: store.enabledUniqueTextLines().isEmpty ? "未添加" : "\(store.enabledUniqueTextLines().count) 条启用",
                            tint: Color(red: 0.20, green: 0.55, blue: 0.48))
            }
            .buttonStyle(.plain)

            NavigationLink {
                MusicManageView(store: store)
            } label: {
                actionLabel(icon: "music.note", title: "背景音乐",
                            detail: store.musicTracks.isEmpty ? "未添加" : "\(store.musicTracks.count) 首",
                            tint: Color(red: 0.76, green: 0.36, blue: 0.50))
            }
            .buttonStyle(.plain)
        }
    }

    private func actionLabel(icon: String, title: String, detail: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 36, height: 36)
                .background(Circle().fill(tint.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
    }

    // MARK: 三步说明

    private var howToCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("三步开始")
                .font(.system(size: 16, weight: .semibold))
            stepRow("1", "允许访问照片", "首次打开点「允许完全访问」。只读取系统相册，不复制、不压缩、不上传。")
            stepRow("2", "选择播放范围", "可多选相册随机播放；或用「自选照片」跨相册多选，按固定顺序播放。")
            stepRow("3", "开始播放", "TXT 文案、音乐、闪回照片在播放设置里调整；点底部「开始播放」全屏轮播。")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func stepRow(_ num: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(num)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 底部开始播放

    private var startBar: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.6)
            Button {
                store.startPlayback()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 17, weight: .bold))
                    Text(summary.count > 0 ? "开始播放" : "先选择照片范围")
                        .font(.system(size: 18, weight: .bold))
                    if summary.count > 0 {
                        Text("· \(summary.count) 张")
                            .font(.system(size: 15, weight: .semibold))
                            .opacity(0.86)
                    }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.accentColor))
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 10)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(summary.count > 0 ? "开始播放，共 \(summary.count) 张照片" : "先选择照片范围")
        }
        .background(.ultraThinMaterial)
    }
}

// MARK: - 顶部主视觉卡片

struct HeroCard: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(LinearGradient(
                    colors: [Color(red: 0.17, green: 0.27, blue: 0.40), Color(red: 0.08, green: 0.11, blue: 0.18)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                        Text("原生版 1.0")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.72))

                    Text("拾光")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)

                    Text("把相册里的回忆，随机放给自己看")
                        .font(.system(size: 13.5))
                        .foregroundColor(.white.opacity(0.86))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    HStack(spacing: 6) {
                        heroChip("原图直读")
                        heroChip("零间隙秒切")
                        heroChip("仅本机")
                    }
                }
                Spacer(minLength: 4)
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.10))
                        .frame(width: 84, height: 84)
                    Image(systemName: "photo.stack.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundColor(.white.opacity(0.86))
                }
            }
            .padding(18)
        }
    }

    private func heroChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundColor(.white.opacity(0.9))
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.14)))
    }
}

// MARK: - 照片访问权限卡片

struct PhotoAccessCard: View {
    @ObservedObject var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield")
                    .foregroundColor(.orange)
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            Text(message)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                switch store.authStatus {
                case .notDetermined:
                    Button("允许访问照片") { store.requestAccessAndLoad() }
                        .buttonStyle(PrimarySmallButtonStyle())
                case .denied, .restricted:
                    Button("去设置开启") { store.openSystemSettings() }
                        .buttonStyle(PrimarySmallButtonStyle())
                    Button("重新检查") { store.requestAccessAndLoad() }
                        .buttonStyle(SecondarySmallButtonStyle())
                case .limited:
                    Button("去设置改为所有照片") { store.openSystemSettings() }
                        .buttonStyle(PrimarySmallButtonStyle())
                    Button("刷新") { store.refreshLibrary() }
                        .buttonStyle(SecondarySmallButtonStyle())
                default:
                    EmptyView()
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var title: String {
        switch store.authStatus {
        case .notDetermined: return "需要访问照片"
        case .denied, .restricted: return "照片访问未开启"
        case .limited: return "当前为「受限访问」"
        default: return "照片访问正常"
        }
    }

    private var message: String {
        switch store.authStatus {
        case .notDetermined:
            return "「拾光」需要读取系统相册里的照片用于本机全屏播放。照片只在设备上读取，不会上传、不会修改，也不会复制占用存储空间。"
        case .denied, .restricted:
            return "播放需要读取系统相册。请在系统设置中允许「拾光」访问照片；App 只读取照片用于本机播放，不会上传或修改相册。"
        case .limited:
            return "受限访问下，只能读取你在系统弹窗里勾选的照片和相册。如果想使用完整相册列表，请到「设置 > 拾光 > 照片」选择「所有照片」。"
        default:
            return ""
        }
    }
}

struct PrimarySmallButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(configuration.isPressed ? 0.7 : 1)))
    }
}

struct SecondarySmallButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemFill)))
    }
}
