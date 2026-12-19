import SwiftUI
import Photos

struct AlbumsView: View {
    @ObservedObject var store: AppStore
    let onStartPlayback: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var filter: Int = 0   // 0 全部相册，1 已选
    @State private var notice: String? = nil

    private var hasAccess: Bool {
        store.authStatus == .authorized || store.authStatus == .limited
    }

    private var selectedAlbums: [AlbumInfo] {
        store.albums.filter { store.settings.albumIds.contains($0.id) }
    }

    private var totalCount: Int {
        // 「全部照片」已包含其它相册，选中它时以全部照片数量为准，避免重复计数
        if let all = selectedAlbums.first(where: { $0.isAll }) {
            return all.count
        }
        return selectedAlbums.reduce(0) { $0 + $1.count }
    }

    private var emptySelectedCount: Int {
        selectedAlbums.filter { $0.count == 0 }.count
    }

    private var visibleAlbums: [AlbumInfo] {
        if filter == 1 {
            return store.albums.filter { store.settings.albumIds.contains($0.id) }
        }
        return store.albums
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !hasAccess {
                    permissionView
                } else {
                    headerArea
                    Divider()
                    if store.albums.isEmpty {
                        VStack(spacing: 10) {
                            ProgressView()
                            Text("正在读取系统相册…")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        albumList
                    }
                    bottomBar
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("选择相册")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("提示", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("好", role: .cancel) {}
            } message: {
                Text(notice ?? "")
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
            if phase == .active, hasAccess {
                store.refreshLibrary()
            }
        }
    }

    // MARK: 头部

    private var headerArea: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("选择要参与轮播的相册（可多选）")
                .font(.system(size: 16, weight: .semibold))
            Text("轮播时会把所有选中相册的照片合并，再整体随机洗牌；不会按相册顺序依次播放。")
                .font(.system(size: 12.5))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if store.authStatus == .limited {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundColor(.orange)
                        .font(.system(size: 14))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("当前为受限访问，只显示你在系统弹窗里勾选的照片/相册。")
                            .font(.system(size: 12.5))
                            .foregroundColor(.secondary)
                        Button("去系统设置改为「所有照片」") { store.openSystemSettings() }
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.10)))
            }

            Picker("筛选", selection: $filter) {
                Text("全部相册 (\(store.albums.count))").tag(0)
                Text("已选 (\(selectedAlbums.count))").tag(1)
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(Color(.systemBackground))
    }

    // MARK: 相册列表

    private var albumList: some View {
        ScrollView {
            if visibleAlbums.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 30))
                        .foregroundColor(.secondary)
                    Text(filter == 1 ? "还没有选中任何相册" : "系统里没有可用的相册")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                    if filter == 1 {
                        Button("查看全部相册") { filter = 0 }
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                .padding(.top, 60)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(visibleAlbums) { album in
                        albumRow(album)
                        if album.id != visibleAlbums.last?.id {
                            Divider().padding(.leading, 92)
                        }
                    }
                }
                .background(Color(.systemBackground))
                .padding(.top, 10)
            }
        }
    }

    private func albumRow(_ album: AlbumInfo) -> some View {
        let isSelected = store.settings.albumIds.contains(album.id)
        return Button {
            store.toggleAlbumSelection(album.id)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Color(.tertiarySystemFill)
                    if let cover = album.coverId {
                        ThumbnailImage(assetId: cover, targetSize: CGSize(width: 180, height: 180))
                    } else {
                        Image(systemName: album.isAll ? "photo.stack" : "photo.on.rectangle")
                            .font(.system(size: 22))
                            .foregroundColor(.secondary)
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 3) {
                    Text(album.title)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(album.isAll ? "系统相册全部照片 · \(album.count) 张" : "\(album.count) 张照片")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundColor(isSelected ? Color.accentColor : Color(.tertiaryLabel))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(isSelected ? Color.accentColor.opacity(0.07) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("相册 \(album.title)，\(album.count) 张照片")
        .accessibilityValue(isSelected ? "已选中" : "未选中")
    }

    // MARK: 底部操作栏

    private var bottomBar: some View {
        VStack(spacing: 8) {
            Divider()
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选 \(selectedAlbums.count) 个相册 · 共 \(totalCount) 张照片")
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if emptySelectedCount > 0 {
                        Text("其中 \(emptySelectedCount) 个所选相册为空，播放时会自动忽略")
                            .font(.system(size: 11.5))
                            .foregroundColor(.orange)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else if selectedAlbums.count > 0 && store.settings.poolMode == "picks" {
                        Text("开始播放将切换到相册随机模式")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 4)
                if !store.settings.albumIds.isEmpty {
                    Button("清空") {
                        store.settings.albumIds = []
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                }
            }
            .padding(.horizontal, 16)

            Button {
                guard totalCount > 0 else {
                    notice = "请先勾选至少一个有照片的相册，再开始播放。"
                    return
                }
                if store.settings.poolMode != "albums" {
                    var s = store.settings
                    s.poolMode = "albums"
                    store.settings = s
                }
                onStartPlayback()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 15, weight: .bold))
                    Text(totalCount > 0 ? "开始播放 · \(totalCount) 张" : "请先勾选相册")
                        .font(.system(size: 17, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(RoundedRectangle(cornerRadius: 15).fill(totalCount > 0 ? Color.accentColor : Color.gray.opacity(0.5)))
                .padding(.horizontal, 16)
            }
            .buttonStyle(.plain)
            .disabled(totalCount == 0)
            .padding(.bottom, 8)
        }
        .background(.ultraThinMaterial)
    }

    // MARK: 无权限视图

    private var permissionView: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44, weight: .regular))
                .foregroundColor(.secondary)
            Text(store.authStatus == .notDetermined ? "需要访问照片" : "照片访问未开启")
                .font(.system(size: 19, weight: .semibold))
            Text("请允许「拾光」读取系统相册，才能选择相册并播放。只读取照片用于本机播放，不复制、不上传、不修改相册。")
                .font(.system(size: 13.5))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            VStack(spacing: 10) {
                if store.authStatus == .notDetermined {
                    Button("允许访问照片") { store.requestAccessAndLoad() }
                        .buttonStyle(PrimarySmallButtonStyle())
                } else {
                    Button("去系统设置开启") { store.openSystemSettings() }
                        .buttonStyle(PrimarySmallButtonStyle())
                    Button("重新检查") { store.requestAccessAndLoad() }
                        .buttonStyle(SecondarySmallButtonStyle())
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
