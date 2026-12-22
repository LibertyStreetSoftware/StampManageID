import AVFoundation
import SwiftUI

struct StartupView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var finished = false

    var body: some View {
        ZStack {
            if finished || reduceMotion || voiceOver {
                RootView()
                    .transition(.identity)
                    .onAppear { finished = true }
            } else {
                LaunchAnimation { finished = true }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
    }
}

private struct LaunchAnimation: View {
    let finish: () -> Void
    @State private var player = AVPlayer()

    var body: some View {
        LaunchArtwork(player: player)
            .ignoresSafeArea()
            .statusBarHidden()
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.2)) { finish() }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
                if let item = note.object as? AVPlayerItem, item === player.currentItem {
                    withAnimation(.easeInOut(duration: 0.85)) { finish() }
                }
            }
            .task {
                guard let url = Bundle.main.url(forResource: "StampLaunch", withExtension: "mp4") else {
                    finish()
                    return
                }
                player.isMuted = true
                player.replaceCurrentItem(with: AVPlayerItem(url: url))
                player.play()

                // Allow the four-second animation to finish, with a one-second buffer for startup.
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { finish() }
            }
            .onDisappear { player.pause() }
    }
}

private struct LaunchArtwork: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> UIViewController {
        // Reuse the system launch layout so the localized credit and first frame stay aligned.
        let storyboard = UIStoryboard(name: "LaunchScreen", bundle: nil)
        guard let controller = storyboard.instantiateInitialViewController(),
              let artwork = controller.view.viewWithTag(1) as? UIImageView else {
            return UIViewController()
        }
        let video = VideoView(frame: artwork.bounds)
        video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        video.isOpaque = false
        let layer = video.layer as! AVPlayerLayer
        layer.videoGravity = .resizeAspectFill
        layer.player = player
        artwork.addSubview(video)
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    private final class VideoView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }
}
