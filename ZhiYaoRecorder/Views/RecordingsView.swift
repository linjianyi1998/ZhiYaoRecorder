import SwiftUI

struct RecordingsView: View {
    @EnvironmentObject var store: RecordingStore
    @EnvironmentObject var audio: AudioService

    @State private var showImportPicker: Bool = false
    @State private var showRecycleBin: Bool = false
    @State private var shareURL: URL? = nil
    @State private var showShareSheet: Bool = false
    @State private var showSearchBar: Bool = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackgroundView(style: store.settings.backgroundStyle)

                VStack(spacing: 0) {
                    if showSearchBar {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.secondary)
                            TextField("搜索联系人、备注或字幕", text: $store.searchText)
                                .textFieldStyle(.plain)
                            if !store.searchText.isEmpty {
                                Button {
                                    store.searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    }

                    if let filter = store.selectedSourceFilter {
                        HStack {
                            Label("筛选：\(filter.displayName)", systemImage: filter.systemIcon)
                                .font(.caption.weight(.medium))
                                .foregroundColor(Color.zyPrimary)
                            Spacer()
                            Button("清除") {
                                store.selectedSourceFilter = nil
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 6)
                    }

                    if store.activeItems.isEmpty {
                        emptyStateView
                    } else {
                        List {
                            ForEach(store.activeItems) { item in
                                NavigationLink {
                                    RecordingDetailView(item: item)
                                } label: {
                                    recordingRow(item)
                                }
                                .buttonStyle(.plain)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 5, leading: 14, bottom: 5, trailing: 14))
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            store.moveToTrashOrDelete(item)
                                        } label: {
                                            Label(store.settings.useRecycleBin ? "回收站" : "删除", systemImage: "trash")
                                        }
                                    }
                                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                        Button {
                                            let url = store.fileURL(for: item)
                                            if FileManager.default.fileExists(atPath: url.path) {
                                                shareURL = url
                                                showShareSheet = true
                                            } else {
                                                store.showToast("演示条目无真实音频文件")
                                            }
                                        } label: {
                                            Label("分享", systemImage: "square.and.arrow.up")
                                        }
                                        .tint(Color.zyPrimary)
                                    }
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                    }

                    if audio.isRecording {
                        activeRecordingBar
                    }
                }
            }
            .navigationTitle("录音")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            if audio.isRecording {
                                store.stopCurrentRecording()
                            } else {
                                store.startNewRecording(source: .memo)
                            }
                        } label: {
                            Image(systemName: audio.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                                .font(.system(size: 21))
                                .foregroundColor(audio.isRecording ? .red : Color.zyPrimary)
                        }

                        Menu {
                        Button {
                            if audio.isRecording {
                                store.stopCurrentRecording()
                            } else {
                                store.startNewRecording(source: .memo)
                            }
                        } label: {
                            Label(audio.isRecording ? "停止当前录音" : "开始新录音", systemImage: audio.isRecording ? "stop.circle" : "record.circle")
                        }

                        Button {
                            withAnimation { showSearchBar.toggle() }
                        } label: {
                            Label("搜索录音", systemImage: "magnifyingglass")
                        }

                        Menu("按来源筛选") {
                            Button("全部") { store.selectedSourceFilter = nil }
                            ForEach(RecordingSource.allCases) { src in
                                Button {
                                    store.selectedSourceFilter = src
                                } label: {
                                    Label(src.displayName, systemImage: src.systemIcon)
                                }
                            }
                        }

                        Divider()

                        Button {
                            showImportPicker = true
                        } label: {
                            Label("导入音频文件", systemImage: "square.and.arrow.down")
                        }

                        Button {
                            showRecycleBin = true
                        } label: {
                            Label("回收站 (\(store.trashedItems.count))", systemImage: "trash")
                        }

                        Button {
                            if let url = store.exportMetadataURL() {
                                shareURL = url
                                showShareSheet = true
                            }
                        } label: {
                            Label("导出元数据 (JSON)", systemImage: "doc.text")
                        }

                        Divider()

                        Button {
                            store.scanExistingTRAppRecordings(silent: false)
                        } label: {
                            Label("扫描 TRApp 历史录音", systemImage: "arrow.triangle.2.circlepath")
                        }

                        Button {
                            store.addDemoSamples()
                        } label: {
                            Label("添加演示条目预览波形", systemImage: "sparkles")
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundColor(Color.zyPrimary)
                    }
                    }
                }
            }
            .sheet(isPresented: $showImportPicker) {
                AudioDocumentPicker { url in
                    store.importAudio(from: url)
                }
            }
            .sheet(isPresented: $showRecycleBin) {
                RecycleBinView()
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = shareURL {
                    ShareSheet(items: [url])
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "waveform.circle")
                .font(.system(size: 62))
                .foregroundColor(Color.zyPrimary.opacity(0.45))
            Text("暂无录音")
                .font(.headline)
            Text("点击右下角悬浮球或下方按钮开始录音\n全部功能免费开放 · 知遥制作")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button {
                    store.startNewRecording(source: .memo)
                } label: {
                    Label("立即录音", systemImage: "mic.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.zyPrimary))
                }

                Button {
                    store.addDemoSamples()
                } label: {
                    Text("预览示例")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(Color.zyPrimary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().stroke(Color.zyPrimary.opacity(0.45), lineWidth: 1))
                }
            }
            Spacer()
        }
        .padding(.horizontal, 32)
    }

    private func recordingRow(_ item: RecordingItem) -> some View {
        let isThisPlaying = audio.playingItemID == item.id && audio.isPlaying
        let progress: Double = {
            guard audio.playingItemID == item.id, audio.playbackDuration > 0 else { return 0 }
            return audio.playbackTime / audio.playbackDuration
        }()

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 10) {
                SourceIconView(
                    source: item.source,
                    large: store.settings.showLargeIcon,
                    showAvatar: store.settings.showContactAvatar,
                    title: item.title
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(store.settings.showContactName ? item.title : "已隐藏名称")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        if item.isSampleDemo {
                            Text("示例")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(.orange)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange.opacity(0.14)))
                        }
                    }

                    Text("\(item.formattedDate) · \(item.format.uppercased()) · \(item.formattedDuration)")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }

                Spacer(minLength: 6)

                VStack(alignment: .trailing, spacing: 5) {
                    Text(item.relativeTimeString)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    Button {
                        let url = store.fileURL(for: item)
                        if item.isSampleDemo || !FileManager.default.fileExists(atPath: url.path) {
                            store.showToast("音频文件不存在")
                        } else {
                            audio.togglePlay(item: item, url: url)
                        }
                    } label: {
                        Image(systemName: isThisPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(isThisPlaying ? .white : Color.zyPrimary)
                            .frame(width: 26, height: 26)
                            .background(
                                Circle()
                                    .fill(isThisPlaying ? Color.orange : Color.zyPrimary.opacity(0.12))
                            )
                    }
                    .buttonStyle(.borderless)
                }
            }

            if store.settings.showWaveformPreview {
                WaveformStripView(
                    samples: item.samples,
                    progress: progress,
                    isPlaying: audio.playingItemID == item.id,
                    onSeek: audio.playingItemID == item.id ? { frac in
                        audio.seek(to: frac)
                    } : nil
                )
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
                .shadow(color: Color.black.opacity(0.045), radius: 8, x: 0, y: 2)
        )
    }

    private var activeRecordingBar: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(audio.isPaused ? Color.orange : Color.red)
                .frame(width: 10, height: 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(audio.isPaused ? "已暂停" : "正在录音")
                    .font(.caption.weight(.semibold))
                Text(formatClock(audio.currentRecordDuration))
                    .font(.system(.subheadline, design: .monospaced).weight(.bold))
            }

            LiveWaveformView(samples: audio.liveSamples)
                .frame(maxWidth: .infinity)

            Button {
                audio.togglePauseRecording()
            } label: {
                Image(systemName: audio.isPaused ? "play.circle.fill" : "pause.circle.fill")
                    .font(.system(size: 30))
                    .foregroundColor(.orange)
            }

            Button {
                store.stopCurrentRecording()
            } label: {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 30))
                    .foregroundColor(.red)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(UIColor.secondarySystemBackground))
                .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 2)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func formatClock(_ t: TimeInterval) -> String {
        let total = max(0, Int(t))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - 录音详情与播放器
struct RecordingDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: RecordingStore
    @EnvironmentObject var audio: AudioService

    @State var item: RecordingItem
    @State private var isTranscribing: Bool = false
    @State private var showShare: Bool = false

    private let rates: [Float] = [1.0, 1.25, 1.5, 2.0]

    var body: some View {
        ZStack {
            AppBackgroundView(style: store.settings.backgroundStyle)

            Form {
                Section("播放与波形") {
                    let url = store.fileURL(for: item)
                    let progress = audio.playingItemID == item.id && audio.playbackDuration > 0
                        ? audio.playbackTime / audio.playbackDuration : 0

                    WaveformStripView(
                        samples: item.samples,
                        progress: progress,
                        isPlaying: audio.playingItemID == item.id
                    ) { frac in
                        if !item.isSampleDemo && FileManager.default.fileExists(atPath: url.path) {
                            if audio.playingItemID != item.id {
                                audio.togglePlay(item: item, url: url)
                            }
                            audio.seek(to: frac)
                        }
                    }
                    .padding(.vertical, 4)

                    HStack {
                        Button {
                            if item.isSampleDemo || !FileManager.default.fileExists(atPath: url.path) {
                                store.showToast("演示条目无真实音频文件")
                            } else {
                                audio.togglePlay(item: item, url: url)
                            }
                        } label: {
                            Label(
                                audio.playingItemID == item.id && audio.isPlaying ? "暂停" : "播放",
                                systemImage: audio.playingItemID == item.id && audio.isPlaying ? "pause.fill" : "play.fill"
                            )
                            .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.zyPrimary)

                        Spacer()

                        Picker("倍速", selection: Binding(
                            get: { audio.playbackRate },
                            set: { audio.setPlaybackRate($0) }
                        )) {
                            ForEach(rates, id: \.self) { r in
                                Text(String(format: "%.2gx", r)).tag(r)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 190)
                    }
                }

                Section("基本信息") {
                    TextField("标题 / 联系人姓名", text: $item.title)
                    Picker("来源", selection: $item.source) {
                        ForEach(RecordingSource.allCases) { src in
                            Label(src.displayName, systemImage: src.systemIcon).tag(src)
                        }
                    }
                    LabeledContent("录制时间", value: item.formattedDate)
                    LabeledContent("格式与大小", value: "\(item.format.uppercased()) · \(item.formattedFileSize)")
                    LabeledContent("时长", value: item.formattedDuration)
                    if !item.locationName.isEmpty {
                        LabeledContent("地点", value: item.locationName)
                    }
                }

                Section("文字字幕（免费）") {
                    if item.transcript.isEmpty {
                        Text("暂无转写文本")
                            .foregroundColor(.secondary)
                    } else {
                        TextEditor(text: $item.transcript)
                            .frame(minHeight: 80)
                    }
                    Button {
                        let url = store.fileURL(for: item)
                        guard !item.isSampleDemo, FileManager.default.fileExists(atPath: url.path) else {
                            store.showToast("演示条目无法转写")
                            return
                        }
                        isTranscribing = true
                        SpeechCaptionService.shared.transcribeFile(url: url) { result in
                            isTranscribing = false
                            switch result {
                            case .success(let text):
                                item.transcript = text
                                store.updateItem(item)
                                store.showToast("转写完成")
                            case .failure(let err):
                                store.showToast(err.localizedDescription)
                            }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "captions.bubble")
                            Text(isTranscribing ? "正在转写..." : "离线/系统语音转文字")
                            Spacer()
                            if isTranscribing {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isTranscribing)
                }

                Section("备注") {
                    TextField("添加备注信息", text: $item.notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                Section {
                    if !item.isSampleDemo {
                        Button {
                            showShare = true
                        } label: {
                            Label("导出 / 分享音频文件", systemImage: "square.and.arrow.up")
                        }
                    }

                    Button(role: .destructive) {
                        store.moveToTrashOrDelete(item)
                        dismiss()
                    } label: {
                        Label(store.settings.useRecycleBin ? "移入回收站" : "彻底删除", systemImage: "trash")
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    store.updateItem(item)
                    store.showToast("已更新录音信息")
                    dismiss()
                }
            }
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [store.fileURL(for: item)])
        }
    }
}
