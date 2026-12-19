import SwiftUI
import UIKit

enum AssetPickerMode {
    case single   // 选择一张闪回照片，点按即选定
    case picks    // 自选照片池：可跨相册多选，按选中顺序固定播放
}

// MARK: - 异步缩略图

struct ThumbnailImage: View {
    let assetId: String
    let targetSize: CGSize

    @State private var image: UIImage? = nil
    @State private var started = false

    var body: some View {
        ZStack {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundColor(Color.white.opacity(0.22))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onAppear {
            guard !started else { return }
            started = true
            PhotoLibrary.shared.requestThumbnail(assetId: assetId, targetSize: targetSize) { img in
                if let img = img { image = img }
            }
        }
    }
}

// MARK: - 自选/闪回照片选择器

struct AssetPickerView: View {
    @ObservedObject var store: AppStore
    let mode: AssetPickerMode
    let initiallySelected: [String]
    let onDone: ([String]) -> Void
    let onCancel: () -> Void

    @State private var initialized = false
    @State private var selectedAlbumId: String = "__all_photos__"
    @State private var refs: [PhotoRef] = []
    @State private var selected: [String] = []
    @State private var selectedSet: Set<String> = []
    @State private var loading = true
    @State private var loadToken = UUID()
    @State private var showOrder = false
    @State private var limitMessage: String? = nil

    private let maxFlashSelection = 1

    private var title: String {
        mode == .single ? "选择闪回照片" : "自选照片"
    }

    private var subtitle: String {
        mode == .single ? "点按照片立即选定为翻页闪回图" : "可跨相册多选 · 按选中顺序固定播放"
    }

    private var currentAlbum: AlbumInfo? {
        store.albums.first(where: { $0.id == selectedAlbumId })
    }

    private var currentAlbumTitle: String {
        if selectedAlbumId == PhotoLibrary.shared.allPhotosId { return "全部照片" }
        return currentAlbum?.title ?? "选择相册"
    }

    private var currentAlbumCount: Int {
        if selectedAlbumId == PhotoLibrary.shared.allPhotosId {
            return store.albums.first(where: { $0.isAll })?.count ?? refs.count
        }
        return currentAlbum?.count ?? refs.count
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            albumStrip
            Divider()
            gridArea
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            guard !initialized else { return }
            initialized = true
            selected = initiallySelected
            selectedSet = Set(initiallySelected)
            if store.albums.isEmpty { store.refreshLibrary() }
            selectedAlbumId = PhotoLibrary.shared.allPhotosId
            loadRefs(albumId: selectedAlbumId)
        }
        .sheet(isPresented: $showOrder, onDismiss: {
            selectedSet = Set(selected)
        }) {
            PicksOrderView(selected: $selected)
        }
        .alert("提示", isPresented: Binding(get: { limitMessage != nil }, set: { if !$0 { limitMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(limitMessage ?? "")
        }
    }

    // MARK: 顶栏

    private var topBar: some View {
        HStack(spacing: 10) {
            Button("取消") { onCancel() }
                .foregroundColor(.secondary)
            Spacer()
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer()
            Button("完成") {
                if mode == .single {
                    if let id = selected.first { onDone([id]) }
                } else {
                    onDone(selected)
                }
            }
            .font(.system(size: 16, weight: .semibold))
            .disabled(selected.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
    }

    // MARK: 相册切换

    private var albumStrip: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(store.albums) { album in
                    Button {
                        guard album.id != selectedAlbumId else { return }
                        selectedAlbumId = album.id
                        loadRefs(albumId: album.id)
                    } label: {
                        HStack {
                            Text(album.title)
                            Text("(\(album.count))")
                            if album.id == selectedAlbumId { Image(systemName: "checkmark") }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 14, weight: .semibold))
                    Text(currentAlbumTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundColor(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color(.secondarySystemBackground)))
            }
            Text("\(refs.count) 张")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
            Spacer()
            if mode == .picks {
                Button {
                    showOrder = true
                } label: {
                    Label("已选 \(selected.count) 张", systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 13, weight: .medium))
                }
                .disabled(selected.count < 2)
            } else {
                Text("点按照片选定")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    // MARK: 照片网格

    private var gridArea: some View {
        ZStack {
            ScrollView {
                let columns = [GridItem(.adaptive(minimum: 84), spacing: 3)]
                LazyVGrid(columns: columns, spacing: 3) {
                    ForEach(refs) { ref in
                        photoCell(ref)
                    }
                }
                .padding(.horizontal, 3)
                .padding(.top, 3)
                .padding(.bottom, 84)
            }
            if loading {
                ProgressView("正在读取照片…")
                    .padding(18)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.systemBackground).opacity(0.94)))
            } else if refs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary)
                    Text("这个相册里没有可用的照片")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                }
            }
            if mode == .picks {
                bottomBar
            }
        }
    }

    private func photoCell(_ ref: PhotoRef) -> some View {
        let isSelected = selectedSet.contains(ref.id)
        let orderIndex = selected.firstIndex(of: ref.id)
        return ZStack(alignment: .topTrailing) {
            Color(.secondarySystemFill)
            ThumbnailImage(assetId: ref.id, targetSize: CGSize(width: 300, height: 300))
            if isSelected {
                Color.accentColor.opacity(0.25)
                ZStack {
                    Circle().fill(Color.accentColor)
                    if mode == .picks, let idx = orderIndex {
                        Text("\(idx + 1)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(2)
                    } else {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                .frame(width: 24, height: 24)
                .padding(5)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { handleTap(ref) }
        .accessibilityLabel("照片 \(ref.width)×\(ref.height)")
        .accessibilityValue(isSelected ? "已选中" : "未选中")
    }

    private var bottomBar: some View {
        VStack {
            Spacer()
            HStack(spacing: 12) {
                Button {
                    selected = []
                    selectedSet = []
                } label: {
                    Label("清空", systemImage: "xmark.circle")
                }
                .disabled(selected.isEmpty)
                Spacer()
                Text("已选 \(selected.count) 张 · 按选中顺序固定播放")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
    }

    // MARK: 逻辑

    private func loadRefs(albumId: String) {
        let token = UUID()
        loadToken = token
        loading = true
        refs = []
        DispatchQueue.global(qos: .userInitiated).async {
            let fetched = PhotoLibrary.shared.fetchRefs(albumId: albumId)
            DispatchQueue.main.async {
                guard self.loadToken == token else { return }
                self.refs = fetched
                self.loading = false
            }
        }
    }

    private func handleTap(_ ref: PhotoRef) {
        if mode == .single {
            onDone([ref.id])
            return
        }
        if let idx = selected.firstIndex(of: ref.id) {
            selected.remove(at: idx)
            selectedSet.remove(ref.id)
        } else {
            selected.append(ref.id)
            selectedSet.insert(ref.id)
        }
    }
}

// MARK: - 自选照片固定顺序调整

struct PicksOrderView: View {
    @Binding var selected: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(selected.enumerated()), id: \.element) { index, id in
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundColor(.secondary)
                                .frame(width: 26, alignment: .leading)
                            ThumbnailImage(assetId: id, targetSize: CGSize(width: 140, height: 140))
                                .frame(width: 46, height: 46)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            Text("固定播放第 \(index + 1) 张")
                                .font(.system(size: 15))
                            Spacer()
                        }
                    }
                    .onDelete { offsets in
                        selected.remove(atOffsets: offsets)
                    }
                    .onMove { offsets, destination in
                        selected.move(fromOffsets: offsets, toOffset: destination)
                    }
                } footer: {
                    Text("按住右侧排序图标拖动调整固定播放顺序；左滑可移除。")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("调整固定播放顺序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
