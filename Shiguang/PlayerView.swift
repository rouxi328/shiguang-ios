import SwiftUI
import UIKit

// MARK: - UIKit 照片舞台：A/B 双图层 + 翻页闪回层，硬切无过渡

final class PhotoStageUIView: UIView {
    private let layerA = UIImageView()
    private let layerB = UIImageView()
    private let flashView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        backgroundColor = .black
        clipsToBounds = true
        for v in [layerA, layerB, flashView] {
            v.contentMode = .scaleAspectFill
            v.clipsToBounds = true
            v.backgroundColor = .black
            v.isHidden = true
            addSubview(v)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layerA.frame = bounds
        layerB.frame = bounds
        flashView.frame = bounds
        CATransaction.commit()
    }

    func setFit(_ cover: Bool) {
        let mode: UIView.ContentMode = cover ? .scaleAspectFill : .scaleAspectFit
        layerA.contentMode = mode
        layerB.contentMode = mode
        flashView.contentMode = mode
    }

    func show(image: UIImage, layer: Int) {
        let incoming = (layer == 0) ? layerA : layerB
        let outgoing = (layer == 0) ? layerB : layerA
        incoming.frame = bounds
        incoming.image = image
        incoming.isHidden = false
        outgoing.isHidden = true
        outgoing.image = nil
        flashView.isHidden = true
    }

    func showFlash(_ image: UIImage) {
        flashView.frame = bounds
        flashView.image = image
        flashView.isHidden = false
        bringSubviewToFront(flashView)
    }

    func hideFlash() {
        flashView.isHidden = true
    }

    func clear() {
        layerA.image = nil
        layerB.image = nil
        flashView.image = nil
        layerA.isHidden = true
        layerB.isHidden = true
        flashView.isHidden = true
    }
}

struct PhotoStageRepresentable: UIViewRepresentable {
    let engine: PlayerEngine

    final class Coordinator {
        var attached = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PhotoStageUIView {
        let view = PhotoStageUIView()
        view.backgroundColor = .black
        engine.attach(stage: view)
        context.coordinator.attached = true
        return view
    }

    func updateUIView(_ uiView: PhotoStageUIView, context: Context) {
        if !context.coordinator.attached {
            engine.attach(stage: uiView)
            context.coordinator.attached = true
        }
    }

    static func dismantleUIView(_ uiView: PhotoStageUIView, coordinator: Coordinator) {
        coordinator.attached = false
    }
}

// MARK: - 读取屏幕安全区（状态栏隐藏时仍能避开刘海与底部横条）

private extension UIApplication {
    var sg_safeAreaInsets: UIEdgeInsets {
        let windows = connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
        let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
        return window?.safeAreaInsets ?? UIEdgeInsets(top: 47, left: 0, bottom: 34, right: 0)
    }
}

// MARK: - 播放器界面

struct PlayerView: View {
    @ObservedObject var store: AppStore
    @ObservedObject var engine: PlayerEngine
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSettings = false
    @State private var showExitConfirm = false

    var body: some View {
        GeometryReader { geo in
            let insets = UIApplication.shared.sg_safeAreaInsets
            let topBase = max(24, insets.top)
            let captionH: CGFloat = engine.captionText.isEmpty ? 0 : 48
            let stageTop = topBase + captionH
            let bottomPad = max(22, insets.bottom + 8)

            ZStack(alignment: .topLeading) {
                Color.black

                // 照片舞台：顶部避开刘海与独立文案条，底部铺满到屏幕边缘
                PhotoStageRepresentable(engine: engine)
                    .frame(width: geo.size.width, height: max(1, geo.size.height - stageTop))
                    .offset(y: stageTop)

                // 顶部文案条（单行，位于照片上方、不遮挡照片）
                if !engine.captionText.isEmpty {
                    ZStack {
                        Color.black
                        Text(engine.captionText)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 18)
                    }
                    .frame(width: geo.size.width, height: captionH)
                    .offset(y: topBase)
                }

                // 左上角随机数字 + 右上角关闭
                HStack(alignment: .center) {
                    Text(engine.numberText)
                        .font(.system(size: 46, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .shadow(color: Color.black.opacity(0.75), radius: 3, x: 0, y: 1)
                        .contentTransition(.numericText())
                        .accessibilityLabel("随机数字 \(engine.numberText)")
                    Spacer(minLength: 8)
                    Button {
                        engine.suspendAuto()
                        showExitConfirm = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 38)
                            .background(Color.black.opacity(0.48))
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("退出播放")
                }
                .frame(width: geo.size.width - 32)
                .padding(.horizontal, 16)
                .padding(.top, stageTop + 8)

                // 播放器内轻提示
                if let toast = engine.toastMessage {
                    Text(toast)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.black.opacity(0.75)))
                        .frame(width: geo.size.width - 32)
                        .padding(.top, stageTop + 64)
                        .transition(.opacity)
                }

                // 底部信息与控制
                VStack(spacing: 10) {
                    if engine.musicAvailable {
                        Button {
                            engine.toggleMusicChip(store: store)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: engine.musicPlaying ? "music.note" : "pause.circle")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(engine.musicChipText)
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(1)
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.52)))
                        }
                        .accessibilityLabel(engine.musicPlaying ? "暂停背景音乐" : "继续背景音乐")
                    }

                    Text(engine.statusText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white.opacity(0.92))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.5)))

                    controlBar
                }
                .padding(.horizontal, 16)
                .padding(.bottom, bottomPad)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)

                if engine.isLoading {
                    ZStack {
                        Color.black
                        VStack(spacing: 14) {
                            ProgressView().progressViewStyle(.circular).tint(.white)
                            Text("正在准备第一张回忆…")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .onAppear {
            // 播放期间不自动锁屏，退出播放后恢复系统自动锁定
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background || phase == .inactive {
                engine.handleSceneBackground(store: store)
            } else if phase == .active {
                engine.handleSceneActive(store: store)
            }
        }
        .onChange(of: showExitConfirm) { isPresented in
            if !isPresented, engine.isActive {
                engine.resumeAfterOverlay(store: store)
            }
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            engine.resumeAfterOverlay(store: store)
        }) {
            PlayerSettingsView(store: store, engine: engine, onResetConfirm: {
                store.resetAllData()
                showSettings = false
            })
        }
        .confirmationDialog("退出播放？", isPresented: $showExitConfirm, titleVisibility: .visible) {
            Button("退出播放", role: .destructive) { closePlayer() }
            Button("继续播放", role: .cancel) {}
        } message: {
            Text("退出后会清空本轮播放进度、已用文案记录与随机顺序；照片、音乐、文案和设置不会丢失。")
        }
    }

    private var primaryIcon: String {
        if store.settings.mode == "manual" { return "forward.end.fill" }
        return engine.isPlaying ? "pause.fill" : "play.fill"
    }

    private var controlBar: some View {
        HStack(spacing: 12) {
            roundButton(icon: "backward.end.fill", size: 46, disabled: !engine.canGoPrev) {
                engine.goPrev(store: store)
            }
            .accessibilityLabel("上一张")

            Button {
                engine.togglePrimary(store: store)
            } label: {
                Image(systemName: primaryIcon)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.black)
                    .frame(width: 60, height: 60)
                    .background(Circle().fill(Color.white.opacity(0.96)))
            }
            .disabled(engine.isLoading)
            .accessibilityLabel(store.settings.mode == "manual" ? "下一张" : (engine.isPlaying ? "暂停" : "继续"))

            roundButton(icon: "forward.end.fill", size: 46, disabled: engine.isLoading) {
                engine.goNext(store: store)
            }
            .accessibilityLabel("下一张")

            Spacer(minLength: 8)

            roundButton(icon: "slider.horizontal.3", size: 46, disabled: false) {
                engine.suspendAuto()
                showSettings = true
            }
            .accessibilityLabel("播放设置")

            Menu {
                if store.settings.mode == "auto" {
                    Button {
                        engine.togglePrimary(store: store)
                    } label: {
                        Label(engine.isPlaying ? "暂停播放" : "继续播放", systemImage: engine.isPlaying ? "pause.fill" : "play.fill")
                    }
                }
                Button {
                    engine.goNext(store: store)
                } label: {
                    Label("下一张", systemImage: "forward.end.fill")
                }
                Button {
                    store.refreshLibrary()
                    engine.refreshPool(store: store)
                    engine.textOptionsChanged(store: store)
                    engine.toast("已按最新相册刷新照片与文案")
                } label: {
                    Label("刷新照片与文案", systemImage: "arrow.clockwise")
                }
                Button {
                    engine.resetTextProgress(store: store)
                } label: {
                    Label("文案重新洗牌", systemImage: "shuffle")
                }
                Divider()
                Button(role: .destructive) {
                    engine.suspendAuto()
                    showExitConfirm = true
                } label: {
                    Label("退出播放", systemImage: "xmark.circle")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Color.black.opacity(0.48)))
            }
            .accessibilityLabel("更多操作")
        }
    }

    private func roundButton(icon: String, size: CGFloat, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(disabled ? Color.white.opacity(0.35) : Color.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.black.opacity(0.48)))
        }
        .disabled(disabled)
    }

    private func closePlayer() {
        engine.stop()
        store.isPlayerPresented = false
    }
}
