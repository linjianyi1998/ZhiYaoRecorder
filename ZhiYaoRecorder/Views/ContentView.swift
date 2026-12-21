import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: RecordingStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedTab: Int = 0

    var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                RecordingsView()
                    .tabItem {
                        Image(systemName: "waveform")
                        Text("录音")
                    }
                    .tag(0)

                SettingsView()
                    .tabItem {
                        Image(systemName: "gearshape")
                        Text("设置")
                    }
                    .tag(1)
            }
            .tint(Color.zyPrimary)
            .dynamicTypeSize(.small ... .large)

            // 悬浮球仅在用户在「设置 → 悬浮球」显式开启预览时显示，默认不在知遥录音主界面遮挡卡片
            if store.settings.floatingBallAlwaysShow && store.settings.appAllowFloatingBall && !auth.isLocked && selectedTab == 0 {
                FloatingBallOverlay()
            }

            // 实时字幕浮层
            if !auth.isLocked {
                LiveCaptionOverlay()
            }

            // Toast
            if let toast = store.toastMessage {
                VStack {
                    Spacer()
                    ToastBannerView(message: toast)
                        .padding(.bottom, 76)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }

            // 面容 ID 锁定遮罩
            if auth.isLocked {
                lockOverlay
            }
        }
    }

    private var lockOverlay: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "faceid")
                    .font(.system(size: 56))
                    .foregroundColor(Color.zyPrimary)
                Text("知遥录音已锁定")
                    .font(.title3.weight(.semibold))
                Button {
                    auth.authenticate { ok, err in
                        if !ok, let err = err {
                            store.showToast(err)
                        }
                    }
                } label: {
                    Label("使用面容 ID 解锁", systemImage: "lock.open.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(Color.zyPrimary))
                }
            }
        }
        .onAppear {
            auth.authenticate { _, _ in }
        }
    }
}
