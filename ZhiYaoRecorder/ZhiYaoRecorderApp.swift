import SwiftUI

@main
struct ZhiYaoRecorderApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = RecordingStore.shared
    @StateObject private var audio = AudioService.shared
    @StateObject private var caption = SpeechCaptionService.shared
    @StateObject private var auth = AuthService.shared
    @StateObject private var webdav = WebDAVServer.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(audio)
                .environmentObject(caption)
                .environmentObject(auth)
                .environmentObject(webdav)
                .preferredColorScheme(store.settings.appearanceMode.colorScheme)
                .onOpenURL { url in
                    handleURL(url)
                }
                .onChange(of: scenePhase) { newPhase in
                    switch newPhase {
                    case .background:
                        if store.settings.enableFaceID {
                            auth.isLocked = true
                        }
                        if store.settings.autoRecord && store.settings.serviceEnabled && !audio.isRecording {
                            BackgroundKeepAliveService.shared.start()
                        }
                    case .active:
                        BackgroundKeepAliveService.shared.stop()
                        if store.settings.enableFaceID && auth.isLocked {
                            auth.authenticate { ok, err in
                                if !ok, let err = err {
                                    store.showToast(err)
                                }
                            }
                        }
                    default:
                        break
                    }
                }
        }
    }

    private func handleURL(_ url: URL) {
        guard url.scheme == "zhiyaorecorder" else { return }
        switch url.host {
        case "record", "start":
            if !audio.isRecording {
                store.startNewRecording(source: .memo)
            }
        case "stop":
            if audio.isRecording {
                store.stopCurrentRecording()
            }
        case "toggle":
            if audio.isRecording {
                store.stopCurrentRecording()
            } else {
                store.startNewRecording(source: .memo)
            }
        default:
            break
        }
    }
}
