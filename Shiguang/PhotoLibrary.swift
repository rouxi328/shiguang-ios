import Foundation
import Photos
import UIKit

/// 直接访问系统「照片」库：只保存 PHAsset 引用，不复制、不压缩、不占用额外几十 GB。
final class PhotoLibrary {
    static let shared = PhotoLibrary()

    let allPhotosId = "__all_photos__"
    let thumbnailManager = PHCachingImageManager()

    private let imageFetchOptions: PHFetchOptions = {
        let o = PHFetchOptions()
        o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return o
    }()

    private init() {}

    // MARK: - 权限

    func authorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func requestAuthorization(completion: @escaping (PHAuthorizationStatus) -> Void) {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
                DispatchQueue.main.async { completion(newStatus) }
            }
        } else {
            DispatchQueue.main.async { completion(status) }
        }
    }

    // MARK: - 相册与照片

    func fetchAlbumInfos() -> [AlbumInfo] {
        var infos: [AlbumInfo] = []
        let all = PHAsset.fetchAssets(with: imageFetchOptions)
        infos.append(AlbumInfo(id: allPhotosId, title: "全部照片", count: all.count,
                               coverId: all.firstObject?.localIdentifier, isAll: true))
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        collections.enumerateObjects { [weak self] collection, _, _ in
            guard let self = self else { return }
            let assets = PHAsset.fetchAssets(in: collection, options: self.imageFetchOptions)
            let title = collection.localizedTitle ?? "未命名相册"
            infos.append(AlbumInfo(id: collection.localIdentifier, title: title, count: assets.count,
                                   coverId: assets.firstObject?.localIdentifier, isAll: false))
        }
        return infos
    }

    func fetchAllImages() -> [PhotoRef] {
        assetsToRefs(PHAsset.fetchAssets(with: imageFetchOptions))
    }

    func fetchRefs(albumId: String) -> [PhotoRef] {
        if albumId == allPhotosId { return fetchAllImages() }
        let collections = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumId], options: nil)
        guard let collection = collections.firstObject else { return [] }
        return assetsToRefs(PHAsset.fetchAssets(in: collection, options: imageFetchOptions))
    }

    func fetchRefs(albumIds: [String]) -> [PhotoRef] {
        var seen = Set<String>()
        var out: [PhotoRef] = []
        for id in albumIds {
            for ref in fetchRefs(albumId: id) where seen.insert(ref.id).inserted {
                out.append(ref)
            }
        }
        return out
    }

    /// 按给定 id 顺序返回仍存在的图片引用
    func fetchRefs(ids: [String]) -> [PhotoRef] {
        guard !ids.isEmpty else { return [] }
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var map: [String: PHAsset] = [:]
        fetched.enumerateObjects { asset, _, _ in
            if asset.mediaType == .image { map[asset.localIdentifier] = asset }
        }
        return ids.compactMap { map[$0] }.map { self.ref(from: $0) }
    }

    func ref(id: String) -> PhotoRef? {
        guard let asset = asset(id: id) else { return nil }
        return ref(from: asset)
    }

    func count(inAlbumId id: String) -> Int {
        if id == allPhotosId { return PHAsset.fetchAssets(with: imageFetchOptions).count }
        let collections = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil)
        guard let collection = collections.firstObject else { return 0 }
        return PHAsset.fetchAssets(in: collection, options: imageFetchOptions).count
    }

    func asset(id: String) -> PHAsset? {
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
        guard let a = fetched.firstObject, a.mediaType == .image else { return nil }
        return a
    }

    private func ref(from asset: PHAsset) -> PhotoRef {
        PhotoRef(id: asset.localIdentifier, width: asset.pixelWidth, height: asset.pixelHeight,
                 creationDate: asset.creationDate)
    }

    private func assetsToRefs(_ result: PHFetchResult<PHAsset>) -> [PhotoRef] {
        var out: [PhotoRef] = []
        out.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            out.append(self.ref(from: asset))
        }
        return out
    }

    // MARK: - 缩略图（仅用于相册/选图网格）

    func requestThumbnail(assetId: String, targetSize: CGSize, completion: @escaping (UIImage?) -> Void) {
        guard let asset = asset(id: assetId) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .fastFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        options.version = .current
        thumbnailManager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: options) { image, _ in
            DispatchQueue.main.async { completion(image) }
        }
    }

    // MARK: - 原图解码（播放用，不写回、不再压缩）

    func loadFullImage(assetId: String, completion: @escaping (UIImage?) -> Void) {
        guard let asset = asset(id: assetId) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        options.resizeMode = .none

        // 保证 completion 在主线程恰好回调一次：取消/失败也回调 nil，避免播放引擎一直等待
        var finished = false
        let finish: (UIImage?) -> Void = { image in
            DispatchQueue.main.async {
                if finished { return }
                finished = true
                completion(image)
            }
        }

        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
            if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
                finish(nil)
                return
            }
            if info?[PHImageErrorKey] != nil {
                finish(nil)
                return
            }
            if let data = data, let image = UIImage(data: data) {
                finish(image)
                return
            }
            // 少数 iCloud/特殊格式退回 requestImage
            let fallback = PHImageRequestOptions()
            fallback.isNetworkAccessAllowed = true
            fallback.deliveryMode = .highQualityFormat
            fallback.version = .current
            fallback.resizeMode = .none
            PHImageManager.default().requestImage(for: asset, targetSize: PHImageManagerMaximumSize,
                                                  contentMode: .aspectFit, options: fallback) { img, fallbackInfo in
                if let degraded = fallbackInfo?[PHImageResultIsDegradedKey] as? Bool, degraded { return }
                if let cancelled = fallbackInfo?[PHImageCancelledKey] as? Bool, cancelled {
                    finish(nil)
                    return
                }
                if fallbackInfo?[PHImageErrorKey] != nil {
                    finish(nil)
                    return
                }
                finish(img)
            }
        }
    }
}
