import Foundation
import Combine
import UIKit
import AVFoundation

private struct LoadedNext {
    let ref: PhotoRef
    let image: UIImage
    let layer: Int
}

/// 播放引擎：随机袋、双缓冲零间隙硬切、随机编号、TXT 文案、翻页闪回、AVPlayer 背景音乐
final class PlayerEngine: ObservableObject {
    @Published var isActive = false
    @Published var isLoading = true
    @Published var numberText = "·"
    @Published var captionText = ""
    @Published var statusText = "准备中"
    @Published var isPlaying = false
    @Published var isManual = false
    @Published var canGoPrev = false
    @Published var fitCover = true
    @Published var musicAvailable = false
    @Published var musicPlaying = false
    @Published var musicChipText = ""
    @Published var toastMessage: String? = nil

    weak var stage: PhotoStageUIView?
    private weak var store: AppStore?

    private var pool: [PhotoRef] = []
    private var bag: [String] = []
    private var sequentialMode = false   // 自选照片：按勾选顺序固定循环，不随机
    private var seqCursor = 0
    private var history: [PlayerEntry] = []
    private var current: PlayerEntry?
    private var currentImage: UIImage?
    private var currentLayer = 0
    private var next: LoadedNext?
    private var nextLoading = false
    private var prefetchToken = 0
    private var pendingAdvance = false
    private var advancing = false
    private var sessionCount = 0

    private var textQueue: [String] = []
    private var usedTexts = Set<String>()

    private var autoWork: DispatchWorkItem?
    private var autoSuspended = false
    private var overlayOpen = false
    private var runToken = 0
    private var lastMode = "auto"
    private var lastMusicEnabled = true

    // 闪回
    private var flashImage: UIImage?
    private var flashImageAssetId: String?
    private var flashRequestedId: String?
    private var flashLoadInFlight = false
    private var flashWaiters: [(UIImage?) -> Void] = []
    private var flashToken = 0

    // 音乐
    private var player: AVPlayer?
    private var musicTracks: [MusicTrack] = []
    private var currentTrackID: UUID?
    private var musicWanted = false
    private var pausedMusicBySystem = false
    private var musicEndObserver: NSObjectProtocol?

    private var toastWork: DispatchWorkItem?

    deinit {
        if let obs = musicEndObserver { NotificationCenter.default.removeObserver(obs) }
        autoWork?.cancel()
        toastWork?.cancel()
    }

    // MARK: - 生命周期

    func attach(stage view: PhotoStageUIView) {
        stage = view
        view.setFit(fitCover)
        if isActive, let img = currentImage {
            view.show(image: img, layer: currentLayer)
        }
    }

    func detach(stage view: PhotoStageUIView) {
        if stage === view { stage = nil }
    }

    func start(store: AppStore) {
        self.store = store
        runToken += 1
        let token = runToken
        clearAuto()
        resetSessionState()

        pool = store.resolvePool()
        guard !pool.isEmpty else {
            isActive = false
            isLoading = false
            store.showToast("播放范围里还没有照片，请先选择相册或自选照片")
            return
        }

        let s = store.settings
        isActive = true
        isLoading = true
        isManual = s.mode == "manual"
        lastMode = s.mode
        fitCover = s.fitMode != "contain"
        stage?.setFit(fitCover)
        numberText = "·"
        captionText = ""
        canGoPrev = false
        statusText = "正在准备第一张回忆…"
        toastMessage = nil

        usedTexts = []
        textQueue = store.enabledUniqueTextLines().shuffled()

        sequentialMode = store.settings.poolMode == "picks"
        seqCursor = 0
        bag = []
        if !sequentialMode {
            refillBag(exclude: nil)
        }

        flashRequestedId = s.flashEnabled ? s.flashAssetId : nil
        invalidateFlashCache()
        if s.flashEnabled, s.flashAssetId != nil {
            ensureFlashImage(store: store) { _ in }
        }

        startMusic(store: store)
        loadFirstCandidate(store: store, token: token, attempts: 4)
    }

    private func resetSessionState() {
        clearAuto()
        pendingAdvance = false
        advancing = false
        autoSuspended = false
        overlayOpen = false
        next = nil
        nextLoading = false
        prefetchToken += 1
        seqCursor = 0
        history = []
        current = nil
        currentImage = nil
        currentLayer = 0
        sessionCount = 0
        isPlaying = false
        canGoPrev = false
        numberText = "·"
        captionText = ""
        toastMessage = nil
        stage?.clear()
    }

    private func failStart(store: AppStore) {
        isActive = false
        isLoading = false
        store.showToast("照片加载失败，无法开始播放")
        store.isPlayerPresented = false
    }

    private func loadFirstCandidate(store: AppStore, token: Int, attempts: Int) {
        guard isActive, runToken == token else { return }
        guard attempts > 0, let first = popFromBag(exclude: nil) else {
            failStart(store: store)
            return
        }
        PhotoLibrary.shared.loadFullImage(assetId: first.id) { [weak self] image in
            guard let self = self, self.runToken == token, self.isActive else { return }
            guard let image = image else {
                self.removeFromPool(first.id)
                self.loadFirstCandidate(store: store, token: token, attempts: attempts - 1)
                return
            }
            let entry = self.makeEntry(ref: first, store: store)
            self.current = entry
            self.currentImage = image
            self.currentLayer = 0
            self.sessionCount = 1
            self.isLoading = false
            self.numberText = String(entry.number)
            self.captionText = self.visibleCaption(for: entry, store: store)
            self.stage?.show(image: image, layer: 0)
            self.isPlaying = store.settings.mode == "auto"
            self.applyChrome(store: store)
            self.prefetchNext(token: token, store: store)
            self.scheduleAuto(store: store)
        }
    }

    func stop() {
        runToken += 1
        clearAuto()
        teardownMusic()
        isActive = false
        isLoading = false
        isPlaying = false
        autoSuspended = false
        overlayOpen = false
        advancing = false
        pendingAdvance = false
        next = nil
        nextLoading = false
        prefetchToken += 1
        history = []
        current = nil
        currentImage = nil
        currentLayer = 0
        pool = []
        bag = []
        sequentialMode = false
        seqCursor = 0
        textQueue = []
        usedTexts = []
        sessionCount = 0
        flashRequestedId = nil
        invalidateFlashCache()
        musicTracks = []
        musicAvailable = false
        musicPlaying = false
        musicChipText = ""
        toastMessage = nil
        stage?.clear()
    }

    // MARK: - 随机袋

    private func refillBag(exclude: String?) {
        var ids = pool.map { $0.id }
        ids.shuffle()
        if ids.count > 1, let ex = exclude, ids.last == ex {
            let j = Int.random(in: 0..<(ids.count - 1))
            ids.swapAt(ids.count - 1, j)
        }
        bag = ids
    }

    private func popFromBag(exclude: String?) -> PhotoRef? {
        if sequentialMode {
            // 自选照片：严格按勾选顺序循环；只有「上一张后再前进」等边界情况才跳过与当前相同的照片
            guard !pool.isEmpty else { return nil }
            if pool.count == 1 { return pool[0] }
            if seqCursor < 0 || seqCursor >= pool.count { seqCursor = 0 }
            var ref = pool[seqCursor]
            if let ex = exclude, ref.id == ex {
                seqCursor = (seqCursor + 1) % pool.count
                ref = pool[seqCursor]
            }
            seqCursor = (seqCursor + 1) % pool.count
            return ref
        }
        for _ in 0..<128 {
            if bag.isEmpty { refillBag(exclude: exclude) }
            guard let id = bag.popLast() else { break }
            if let found = pool.first(where: { $0.id == id }) { return found }
        }
        return pool.randomElement()
    }

    /// 从播放池移除一张加载失败/失效的照片，并同步随机袋或固定顺序游标
    private func removeFromPool(_ id: String) {
        guard let idx = pool.firstIndex(where: { $0.id == id }) else {
            bag.removeAll { $0 == id }
            return
        }
        pool.remove(at: idx)
        bag.removeAll { $0 == id }
        if sequentialMode {
            if pool.isEmpty {
                seqCursor = 0
            } else {
                if idx < seqCursor { seqCursor -= 1 }
                seqCursor = seqCursor % pool.count
            }
        }
    }

    // MARK: - 文案与编号

    private func makeEntry(ref: PhotoRef, store: AppStore) -> PlayerEntry {
        let s = store.settings
        let lo = min(s.numberMin, s.numberMax)
        let hi = max(s.numberMin, s.numberMax)
        let number = Int.random(in: lo...hi)
        return PlayerEntry(ref: ref, number: number, caption: drawCaption(store: store))
    }

    private func drawCaption(store: AppStore) -> String? {
        guard store.settings.txtEnabled else { return nil }
        if textQueue.isEmpty {
            let remaining = store.enabledUniqueTextLines().filter { !usedTexts.contains($0) }
            textQueue = remaining.shuffled()
        }
        guard let line = textQueue.popLast() else { return nil }
        usedTexts.insert(line)
        return line
    }

    private func visibleCaption(for entry: PlayerEntry, store: AppStore) -> String {
        store.settings.txtEnabled ? (entry.caption ?? "") : ""
    }

    func textOptionsChanged(store: AppStore) {
        guard isActive else { return }
        let remaining = store.enabledUniqueTextLines().filter { !usedTexts.contains($0) }
        textQueue = remaining.shuffled()
        if let cur = current {
            captionText = visibleCaption(for: cur, store: store)
        }
    }

    func resetTextProgress(store: AppStore) {
        guard isActive else { return }
        usedTexts = []
        textQueue = store.enabledUniqueTextLines().shuffled()
        if let cur = current {
            captionText = visibleCaption(for: cur, store: store)
        }
        toast("本轮文案已重新洗牌，下一张照片生效")
    }

    // MARK: - 预加载 / 切页

    private func prefetchNext(token: Int, store: AppStore) {
        guard isActive, runToken == token, next == nil, !nextLoading else { return }
        guard let ref = popFromBag(exclude: current?.ref.id) else {
            pendingAdvance = false
            if pool.isEmpty, isActive, current != nil {
                if isPlaying { isPlaying = false }
                applyChrome(store: store)
                toast("播放范围里已没有可播放的照片")
            }
            return
        }
        prefetchToken += 1
        let pToken = prefetchToken
        let hiddenLayer = currentLayer == 0 ? 1 : 0
        nextLoading = true
        PhotoLibrary.shared.loadFullImage(assetId: ref.id) { [weak self] image in
            guard let self = self, self.isActive, self.runToken == token, self.prefetchToken == pToken else { return }
            self.nextLoading = false
            if let image = image {
                // 刷新播放范围后，旧范围里预取的这张不再使用，按新范围重新预取
                guard self.pool.contains(where: { $0.id == ref.id }) else {
                    self.next = nil
                    self.prefetchNext(token: token, store: store)
                    return
                }
                self.next = LoadedNext(ref: ref, image: image, layer: hiddenLayer)
                if self.pendingAdvance {
                    self.pendingAdvance = false
                    self.goNext(store: store)
                }
            } else {
                self.removeFromPool(ref.id)
                // 池里还有照片就继续换一张；池已空时 prefetchNext 会暂停并提示
                self.prefetchNext(token: token, store: store)
            }
        }
    }

    /// 菜单「刷新照片与文案」：重新读取播放范围并重建随机袋 / 预取下一张
    func refreshPool(store: AppStore) {
        guard isActive else { return }
        let newPool = store.resolvePool()
        pool = newPool

        if newPool.isEmpty {
            prefetchToken += 1
            pendingAdvance = false
            next = nil
            nextLoading = false
            bag = []
            if isPlaying { isPlaying = false }
            applyChrome(store: store)
            toast("播放范围里已没有可播放的照片")
            return
        }

        bag.removeAll()
        if sequentialMode {
            // 固定顺序：下一张的游标接在「已预取的下一张」之后；否则接在当前照片之后
            if let loadedNext = next, let idx = newPool.firstIndex(where: { $0.id == loadedNext.ref.id }) {
                seqCursor = (idx + 1) % newPool.count
            } else if let cur = current, let idx = newPool.firstIndex(where: { $0.id == cur.ref.id }) {
                seqCursor = (idx + 1) % newPool.count
            } else {
                seqCursor = 0
            }
        } else {
            refillBag(exclude: current?.ref.id)
            // 已预取且继续沿用的下一张不能同时留在随机袋里，否则切过去后可能紧接着重复
            if let nid = next?.ref.id {
                bag.removeAll { $0 == nid }
            }
        }

        if !advancing {
            if let loadedNext = next, !newPool.contains(where: { $0.id == loadedNext.ref.id }) {
                prefetchToken += 1
                next = nil
            }
            if next == nil {
                if nextLoading {
                    // 正在预取的旧照片：作废这次预取，立刻按新范围重新预取
                    prefetchToken += 1
                    nextLoading = false
                }
                if current != nil {
                    prefetchNext(token: runToken, store: store)
                }
            }
        }
        if let cur = current {
            captionText = visibleCaption(for: cur, store: store)
        }
        applyChrome(store: store)
        scheduleAuto(store: store)
    }

    func goNext(store: AppStore) {
        guard isActive, current != nil else { return }
        if advancing { return }
        guard let target = next else {
            pendingAdvance = true
            if !nextLoading { prefetchNext(token: runToken, store: store) }
            return
        }
        advancing = true
        let s = store.settings
        let shouldFlash = s.flashEnabled && s.flashAssetId != nil
        if shouldFlash {
            ensureFlashImage(store: store) { [weak self] image in
                guard let self = self, self.isActive else { return }
                guard let image = image else {
                    self.performAdvance(target: target, store: store)
                    return
                }
                self.stage?.showFlash(image)
                let ms = max(60, min(300, store.settings.flashDurationMs))
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(ms)) { [weak self] in
                    guard let self = self, self.isActive else { return }
                    self.performAdvance(target: target, store: store)
                }
            }
        } else {
            performAdvance(target: target, store: store)
        }
    }

    /// 同步硬切：图层、编号、文案在同一个主线程 runloop 内一起更新，无过渡、无黑屏帧
    private func performAdvance(target: LoadedNext, store: AppStore) {
        guard isActive, let currentNext = next, currentNext.ref.id == target.ref.id else {
            advancing = false
            stage?.hideFlash()
            return
        }
        let entry = makeEntry(ref: currentNext.ref, store: store)
        if let cur = current {
            history.append(cur)
            if history.count > 60 { history.removeFirst(history.count - 60) }
        }
        current = entry
        currentImage = currentNext.image
        currentLayer = currentNext.layer
        sessionCount += 1
        numberText = String(entry.number)
        captionText = visibleCaption(for: entry, store: store)
        stage?.show(image: currentNext.image, layer: currentNext.layer) // 内部同时隐藏 flash
        next = nil
        nextLoading = false
        pendingAdvance = false
        advancing = false
        prefetchToken += 1
        applyChrome(store: store)
        prefetchNext(token: runToken, store: store)
        scheduleAuto(store: store)
    }

    func goPrev(store: AppStore) {
        guard isActive, !advancing, let prevEntry = history.last else { return }
        clearAuto()
        advancing = true
        pendingAdvance = false
        next = nil
        nextLoading = false
        prefetchToken += 1
        stage?.hideFlash()
        let token = runToken
        PhotoLibrary.shared.loadFullImage(assetId: prevEntry.ref.id) { [weak self] image in
            guard let self = self, self.isActive, self.runToken == token else { return }
            guard let image = image else {
                self.advancing = false
                self.applyChrome(store: store)
                self.scheduleAuto(store: store)
                self.toast("上一张照片加载失败")
                return
            }
            self.history.removeLast()
            let hidden = self.currentLayer == 0 ? 1 : 0
            self.current = prevEntry
            self.currentImage = image
            self.currentLayer = hidden
            self.numberText = String(prevEntry.number)
            self.captionText = self.visibleCaption(for: prevEntry, store: store)
            self.stage?.show(image: image, layer: hidden)
            self.advancing = false
            self.pendingAdvance = false
            if self.sequentialMode, let idx = self.pool.firstIndex(where: { $0.id == prevEntry.ref.id }) {
                // 固定顺序模式下回到上一张后，继续前进时仍按顺序从它的下一张开始
                self.seqCursor = (idx + 1) % self.pool.count
            }
            self.applyChrome(store: store)
            self.prefetchNext(token: token, store: store)
            self.scheduleAuto(store: store)
        }
    }

    // MARK: - 播放控制

    func togglePrimary(store: AppStore) {
        guard isActive, current != nil else { return }
        if store.settings.mode == "manual" {
            goNext(store: store)
            return
        }
        isPlaying.toggle()
        applyChrome(store: store)
        if isPlaying { scheduleAuto(store: store) } else { clearAuto() }
    }

    /// 打开设置面板 / 确认框时暂停自动轮播计时，直到面板关闭
    func suspendAuto() {
        overlayOpen = true
        clearAuto()
    }

    func resumeAfterOverlay(store: AppStore) {
        overlayOpen = false
        autoSuspended = false
        scheduleAuto(store: store)
    }

    /// App 退到后台：暂停自动轮播计时与音乐，返回后保持暂停状态，等待用户继续
    func handleSceneBackground(store: AppStore) {
        guard isActive else { return }
        autoSuspended = true
        clearAuto()
        if store.settings.mode == "auto", isPlaying {
            isPlaying = false
            applyChrome(store: store)
        }
        if musicPlaying, let p = player {
            p.pause()
            pausedMusicBySystem = true
        }
    }

    func handleSceneActive(store: AppStore) {
        guard isActive else { return }
        if pausedMusicBySystem, musicWanted, let p = player {
            p.play()
        }
        pausedMusicBySystem = false
        autoSuspended = false
        // 若返回时仍有设置面板等浮层打开，等它关闭后再恢复自动轮播计时
        if !overlayOpen {
            scheduleAuto(store: store)
        }
    }

    private func clearAuto() {
        autoWork?.cancel()
        autoWork = nil
    }

    private func scheduleAuto(store: AppStore) {
        clearAuto()
        guard isActive, !autoSuspended, !overlayOpen, current != nil, !advancing else { return }
        guard store.settings.mode == "auto", isPlaying else { return }
        let token = runToken
        let delay = max(1.0, min(30.0, store.settings.interval))
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.isActive, self.runToken == token else { return }
            self.autoWork = nil
            guard !self.autoSuspended, !self.overlayOpen, self.isPlaying, store.settings.mode == "auto" else { return }
            self.goNext(store: store)
        }
        autoWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func applyChrome(store: AppStore) {
        let s = store.settings
        isManual = s.mode == "manual"
        fitCover = s.fitMode != "contain"
        stage?.setFit(fitCover)
        guard isActive else { return }
        if current == nil {
            statusText = "正在准备第一张回忆…"
        } else if isManual {
            statusText = "手动翻页 · 第 \(sessionCount) 张"
        } else if isPlaying {
            statusText = "自动轮播 · \(sgIntervalLabel(s.interval)) · 第 \(sessionCount) 张"
        } else {
            statusText = "已暂停 · 第 \(sessionCount) 张"
        }
        canGoPrev = !history.isEmpty && current != nil
        updateMusicChrome()
    }

    func applySettings(store: AppStore) {
        guard isActive else { return }
        let s = store.settings

        if s.mode != lastMode {
            lastMode = s.mode
            if s.mode == "auto" {
                isPlaying = true
            } else {
                isPlaying = false
                clearAuto()
            }
        }

        if s.musicEnabled != lastMusicEnabled {
            lastMusicEnabled = s.musicEnabled
            if s.musicEnabled {
                musicWanted = true
                updateMusic(store: store)
                if let p = player, musicAvailable {
                    p.play()
                    musicPlaying = true
                }
            } else {
                musicWanted = false
                musicAvailable = false
                if let p = player { p.pause() }
                musicPlaying = false
            }
            updateMusicChrome()
        }

        let requested = s.flashEnabled ? s.flashAssetId : nil
        if requested != flashRequestedId {
            flashRequestedId = requested
            invalidateFlashCache()
        }

        if let cur = current {
            if store.settings.txtEnabled, cur.caption == nil, let line = drawCaption(store: store) {
                // 当前照片是在关闭文案时出现的：重新打开文案后补配一行，并立即显示
                let updated = PlayerEntry(ref: cur.ref, number: cur.number, caption: line)
                current = updated
                captionText = line
            } else {
                captionText = visibleCaption(for: cur, store: store)
            }
        }
        applyChrome(store: store)
        scheduleAuto(store: store)
    }

    // MARK: - 翻页闪回

    private func invalidateFlashCache() {
        flashToken += 1
        flashLoadInFlight = false
        flashImage = nil
        flashImageAssetId = nil
        let waiters = flashWaiters
        flashWaiters = []
        for w in waiters { w(nil) }
    }

    private func ensureFlashImage(store: AppStore, completion: @escaping (UIImage?) -> Void) {
        let s = store.settings
        guard s.flashEnabled, let id = s.flashAssetId else {
            completion(nil)
            return
        }
        if flashImageAssetId == id, let img = flashImage {
            completion(img)
            return
        }
        if flashLoadInFlight {
            flashWaiters.append(completion)
            return
        }
        flashLoadInFlight = true
        flashWaiters.append(completion)
        flashToken += 1
        let token = flashToken
        PhotoLibrary.shared.loadFullImage(assetId: id) { [weak self] image in
            guard let self = self else { return }
            if token != self.flashToken {
                return
            }
            self.flashLoadInFlight = false
            if let image = image {
                self.flashImage = image
                self.flashImageAssetId = id
            } else {
                self.flashImage = nil
                self.flashImageAssetId = nil
            }
            let waiters = self.flashWaiters
            self.flashWaiters = []
            let result = self.flashImage
            for w in waiters { w(result) }
        }
    }

    // MARK: - 音乐（AVPlayer）

    private func startMusic(store: AppStore) {
        teardownMusic()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        musicTracks = store.musicTracks
        let enabled = store.settings.musicEnabled
        lastMusicEnabled = enabled
        musicAvailable = enabled && !musicTracks.isEmpty
        musicWanted = musicAvailable
        if musicAvailable, let first = musicTracks.first {
            setTrack(first, autoplay: true)
        }
        updateMusicChrome()
    }

    private func teardownMusic() {
        if let obs = musicEndObserver {
            NotificationCenter.default.removeObserver(obs)
            musicEndObserver = nil
        }
        player?.pause()
        player = nil
        currentTrackID = nil
        musicWanted = false
        musicPlaying = false
        pausedMusicBySystem = false
    }

    private func setTrack(_ track: MusicTrack, autoplay: Bool) {
        guard let store = store else { return }
        let url = store.musicURL(for: track)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let item = AVPlayerItem(url: url)
        if let p = player {
            p.replaceCurrentItem(with: item)
        } else {
            player = AVPlayer(playerItem: item)
        }
        currentTrackID = track.id
        if musicEndObserver == nil {
            musicEndObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
            ) { [weak self] note in
                guard let self = self, self.isActive, self.musicWanted, !self.musicTracks.isEmpty else { return }
                if let endedItem = note.object as? AVPlayerItem, endedItem !== self.player?.currentItem { return }
                self.playNextTrack()
            }
        }
        if autoplay {
            player?.play()
            musicWanted = true
            musicPlaying = true
        } else {
            musicPlaying = false
        }
        updateMusicChrome()
    }

    private func playNextTrack() {
        guard !musicTracks.isEmpty else { return }
        let idx = musicTracks.firstIndex(where: { $0.id == currentTrackID }) ?? -1
        let nextTrack = musicTracks[(idx + 1) % musicTracks.count]
        setTrack(nextTrack, autoplay: true)
    }

    /// 曲库发生变化（添加/删除音乐）时调用
    func updateMusic(store: AppStore) {
        guard isActive else { return }
        let hadAvailable = musicAvailable
        musicTracks = store.musicTracks
        let enabled = store.settings.musicEnabled
        lastMusicEnabled = enabled
        musicAvailable = enabled && !musicTracks.isEmpty
        guard musicAvailable else {
            player?.pause()
            musicWanted = false
            musicPlaying = false
            currentTrackID = nil
            updateMusicChrome()
            return
        }
        if let cid = currentTrackID, musicTracks.contains(where: { $0.id == cid }), player != nil {
            updateMusicChrome()
            return
        }
        let becameAvailable = !hadAvailable
        if becameAvailable { musicWanted = true }
        setTrack(musicTracks[0], autoplay: musicWanted)
        updateMusicChrome()
    }

    func toggleMusicChip(store: AppStore) {
        guard isActive, musicAvailable, store.settings.musicEnabled else { return }
        if musicPlaying {
            player?.pause()
            musicPlaying = false
            musicWanted = false
        } else {
            if player == nil, let first = musicTracks.first {
                setTrack(first, autoplay: false)
            }
            player?.play()
            musicPlaying = true
            musicWanted = true
        }
        updateMusicChrome()
    }

    private func updateMusicChrome() {
        guard isActive, musicAvailable, let track = musicTracks.first(where: { $0.id == currentTrackID }) ?? musicTracks.first else {
            musicAvailable = false
            musicChipText = ""
            return
        }
        musicChipText = musicPlaying ? track.name : "\(track.name) · 已暂停"
    }

    // MARK: - 播放器内提示

    func toast(_ text: String) {
        toastMessage = text
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.toastMessage = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }
}
