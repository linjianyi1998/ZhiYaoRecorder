import Foundation
import Speech
import AVFoundation

final class SpeechCaptionService: ObservableObject {
    static let shared = SpeechCaptionService()

    @Published var liveText: String = ""
    @Published var isListening: Bool = false
    @Published var statusMessage: String = ""

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var clearTimer: Timer?

    private init() {}

    func requestAuthorization(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                completion(status == .authorized)
            }
        }
    }

    func startLiveCaption(staySeconds: Double = 4.0) {
        requestAuthorization { [weak self] granted in
            guard let self = self, granted else {
                self?.statusMessage = "未授权语音识别权限"
                return
            }
            self.stopLiveCaption()
            guard let recognizer = self.recognizer, recognizer.isAvailable else {
                self.statusMessage = "中文语音识别暂不可用"
                return
            }

            let engine = AVAudioEngine()
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                req.append(buffer)
            }

            engine.prepare()
            do {
                try engine.start()
            } catch {
                self.statusMessage = "实时字幕启动失败: \(error.localizedDescription)"
                return
            }

            self.audioEngine = engine
            self.request = req
            self.isListening = true
            self.statusMessage = "正在实时识别..."

            self.task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                guard let self = self else { return }
                if let result = result {
                    DispatchQueue.main.async {
                        self.liveText = result.bestTranscription.formattedString
                        self.resetClearTimer(after: staySeconds)
                    }
                }
                if error != nil || (result?.isFinal ?? false) {
                    DispatchQueue.main.async {
                        self.stopLiveCaption()
                    }
                }
            }
        }
    }

    func stopLiveCaption() {
        clearTimer?.invalidate()
        clearTimer = nil
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine = nil
        isListening = false
    }

    private func resetClearTimer(after seconds: Double) {
        clearTimer?.invalidate()
        guard seconds > 0 else { return }
        clearTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.liveText = ""
        }
    }

    func transcribeFile(url: URL, completion: @escaping (Result<String, Error>) -> Void) {
        requestAuthorization { [weak self] granted in
            guard granted else {
                completion(.failure(NSError(domain: "ZhiYaoRecorder", code: -10, userInfo: [NSLocalizedDescriptionKey: "未授权语音识别权限"])))
                return
            }
            guard let recognizer = self?.recognizer, recognizer.isAvailable else {
                completion(.failure(NSError(domain: "ZhiYaoRecorder", code: -11, userInfo: [NSLocalizedDescriptionKey: "语音识别服务不可用"])))
                return
            }
            let req = SFSpeechURLRecognitionRequest(url: url)
            req.shouldReportPartialResults = false
            recognizer.recognitionTask(with: req) { result, error in
                if let error = error {
                    DispatchQueue.main.async { completion(.failure(error)) }
                    return
                }
                if let result = result, result.isFinal {
                    DispatchQueue.main.async { completion(.success(result.bestTranscription.formattedString)) }
                }
            }
        }
    }
}
