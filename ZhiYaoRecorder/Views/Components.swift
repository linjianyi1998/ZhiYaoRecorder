import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 柔和云雾背景（还原截图淡蓝紫渐变感）
struct AppBackgroundView: View {
    let style: BackgroundStyle
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.08, green: 0.10, blue: 0.13),
                        Color(red: 0.10, green: 0.12, blue: 0.17)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                switch style {
                case .pure:
                    Color(UIColor.systemGroupedBackground)
                case .aurora:
                    LinearGradient(
                        colors: [
                            Color(red: 0.90, green: 0.96, blue: 0.99),
                            Color(red: 0.94, green: 0.93, blue: 0.99),
                            Color(red: 0.97, green: 0.95, blue: 0.98)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                case .mist:
                    LinearGradient(
                        colors: [
                            Color(red: 0.95, green: 0.96, blue: 0.97),
                            Color(red: 0.96, green: 0.95, blue: 0.98),
                            Color(red: 0.98, green: 0.93, blue: 0.96)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - 波形预览条（柔和细腻）
struct WaveformStripView: View {
    let samples: [Float]
    let progress: Double // 0...1
    let isPlaying: Bool
    var onSeek: ((Double) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let count = max(1, samples.count)
            let gap: CGFloat = 1.8
            let barW = max(1.5, (w - CGFloat(count - 1) * gap - 14) / CGFloat(count))
            let midY = h / 2

            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color(red: 0.94, green: 0.96, blue: 0.985))

                HStack(alignment: .center, spacing: gap) {
                    ForEach(Array(samples.enumerated()), id: \.offset) { idx, amp in
                        let frac = Double(idx) / Double(max(1, count - 1))
                        let active = isPlaying && frac <= progress
                        let barH = max(2.2, CGFloat(amp) * (h - 9))
                        Capsule()
                            .fill(active ? Color.orange : Color(red: 0.24, green: 0.49, blue: 0.74).opacity(0.85))
                            .frame(width: barW, height: barH)
                            .position(x: barW / 2, y: midY)
                            .frame(width: barW, height: h)
                    }
                }
                .padding(.horizontal, 7)
            }
            .contentShape(Rectangle())
            .modifier(OptionalSeekGesture(enabled: onSeek != nil, width: w, onSeek: onSeek))
        }
        .frame(height: 28)
    }
}

private struct OptionalSeekGesture: ViewModifier {
    let enabled: Bool
    let width: CGFloat
    let onSeek: ((Double) -> Void)?

    func body(content: Content) -> some View {
        if enabled, let onSeek = onSeek {
            content.gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        guard width > 0 else { return }
                        let f = max(0, min(1, value.location.x / width))
                        onSeek(f)
                    }
            )
        } else {
            content
        }
    }
}

// MARK: - 实时跳动声波（录音中）
struct LiveWaveformView: View {
    let samples: [Float]
    let count: Int = 36

    var body: some View {
        let display: [Float] = {
            if samples.count >= count {
                return Array(samples.suffix(count))
            }
            return Array(repeating: 0.08, count: count - samples.count) + samples
        }()

        HStack(alignment: .center, spacing: 2.5) {
            ForEach(Array(display.enumerated()), id: \.offset) { _, amp in
                Capsule()
                    .fill(Color.zyPrimary)
                    .frame(width: 2.8, height: max(4, CGFloat(amp) * 26))
                    .animation(.easeOut(duration: 0.08), value: amp)
            }
        }
        .frame(height: 28)
    }
}

// MARK: - 来源圆形徽章图标（统一柔和高级配色，支持联系人首字头像模式）
struct SourceIconView: View {
    let source: RecordingSource
    let large: Bool
    var showAvatar: Bool = false
    var title: String = ""

    private var tintColor: Color {
        switch source {
        case .wechat: return Color(red: 0.10, green: 0.68, blue: 0.42)
        case .incoming: return Color(red: 0.12, green: 0.47, blue: 0.85)
        case .outgoing: return Color(red: 0.36, green: 0.44, blue: 0.86)
        case .memo: return Color(red: 0.90, green: 0.56, blue: 0.14)
        }
    }

    var body: some View {
        let box: CGFloat = large ? 32 : 28
        let iconSize: CGFloat = large ? 14.5 : 13
        let firstChar = title.trimmingCharacters(in: .whitespaces).first.map { String($0) } ?? ""

        if showAvatar && !firstChar.isEmpty {
            ZStack {
                Circle()
                    .fill(tintColor.opacity(0.18))
                Text(firstChar)
                    .font(.system(size: large ? 14 : 12.5, weight: .bold))
                    .foregroundColor(tintColor)
            }
            .frame(width: box, height: box)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(tintColor.opacity(0.13))
                Image(systemName: source.systemIcon)
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundColor(tintColor)
            }
            .frame(width: box, height: box)
        }
    }
}

// MARK: - 可拖拽悬浮球
struct FloatingBallOverlay: View {
    @EnvironmentObject var store: RecordingStore
    @EnvironmentObject var audio: AudioService
    @EnvironmentObject var caption: SpeechCaptionService

    @State private var position: CGPoint = CGPoint(x: UIScreen.main.bounds.width - 40, y: UIScreen.main.bounds.height - 122)
    @State private var isDragging: Bool = false

    var body: some View {
        let size = CGFloat(max(42, min(78, store.settings.floatingBallSize)))
        let opacity = isDragging || audio.isRecording ? 1.0 : store.settings.floatingBallIdleOpacity

        ZStack {
            Circle()
                .fill(audio.isRecording ? Color.red.opacity(0.92) : Color.zyPrimary.opacity(0.92))
                .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 4)

            if store.settings.floatingBallShowLevelMeter && audio.isRecording {
                Circle()
                    .stroke(Color.white.opacity(0.45), lineWidth: 2.5)
                    .scaleEffect(1.0 + CGFloat(audio.currentLevel) * 0.28)
                    .animation(.easeOut(duration: 0.08), value: audio.currentLevel)
            }

            Image(systemName: audio.isRecording ? "stop.fill" : "waveform")
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
        .opacity(opacity)
        .position(position)
        .gesture(
            DragGesture()
                .onChanged { value in
                    isDragging = true
                    let pad = size / 2 + 8
                    let maxX = UIScreen.main.bounds.width - pad
                    let maxY = UIScreen.main.bounds.height - 96
                    position = CGPoint(
                        x: max(pad, min(maxX, value.location.x)),
                        y: max(68, min(maxY, value.location.y))
                    )
                }
                .onEnded { _ in
                    isDragging = false
                }
        )
        .onTapGesture {
            if audio.isRecording {
                store.stopCurrentRecording()
            } else {
                store.startNewRecording(source: .memo)
            }
        }
        .onLongPressGesture(minimumDuration: 0.5) {
            if store.settings.hapticFeedback {
                NotificationHapticsService.shared.impact(.heavy)
            }
            switch store.settings.floatingBallLongPressAction {
            case "开始/停止录音":
                if audio.isRecording {
                    store.stopCurrentRecording()
                } else {
                    store.startNewRecording(source: .memo)
                }
            case "无动作":
                break
            default:
                if caption.isListening {
                    caption.stopLiveCaption()
                    store.showToast("已关闭实时字幕")
                } else {
                    store.settings.liveCaptionEnabled = true
                    caption.startLiveCaption(staySeconds: store.settings.captionStaySeconds)
                    store.showToast("已开启实时字幕")
                }
            }
        }
    }
}

// MARK: - 实时字幕浮层
struct LiveCaptionOverlay: View {
    @EnvironmentObject var store: RecordingStore
    @EnvironmentObject var caption: SpeechCaptionService

    var body: some View {
        let text = caption.liveText.isEmpty ? (caption.isListening ? "正在聆听..." : "") : caption.liveText
        if !text.isEmpty {
            VStack {
                Text(text)
                    .font(.system(size: store.settings.captionFontSize, weight: .medium))
                    .lineLimit(store.settings.captionMaxLines)
                    .foregroundColor(store.settings.captionStyle == "纯净白底" ? .primary : .white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(store.settings.captionStyle == "纯净白底" ? Color.white.opacity(0.92) : Color.black.opacity(0.76))
                            .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 4)
                    )
                    .padding(.horizontal, 20)
                    .padding(.top, 56)
                Spacer()
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

// MARK: - 系统分享 Sheet
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - 音频文件导入选择器
struct AudioDocumentPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [.audio, .mpeg4Audio, .wav, .mp3]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                onPick(url)
            }
        }
    }
}

// MARK: - Toast 提示条
struct ToastBannerView: View {
    let message: String
    var body: some View {
        Text(message)
            .font(.subheadline.weight(.medium))
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(Color.black.opacity(0.82)))
            .shadow(radius: 6)
    }
}
