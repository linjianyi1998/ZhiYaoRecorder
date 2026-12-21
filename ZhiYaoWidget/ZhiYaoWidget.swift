import WidgetKit
import SwiftUI

struct ZhiYaoEntry: TimelineEntry {
    let date: Date
}

struct ZhiYaoProvider: TimelineProvider {
    func placeholder(in context: Context) -> ZhiYaoEntry {
        ZhiYaoEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (ZhiYaoEntry) -> Void) {
        completion(ZhiYaoEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ZhiYaoEntry>) -> Void) {
        let entry = ZhiYaoEntry(date: Date())
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct ZhiYaoWidgetEntryView: View {
    var entry: ZhiYaoProvider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(Color(red: 0.08, green: 0.37, blue: 0.66))
                Text("知遥录音")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.primary)
            }

            Spacer()

            HStack(spacing: 8) {
                Link(destination: URL(string: "zhiyaorecorder://start")!) {
                    Label("录音", systemImage: "mic.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color(red: 0.08, green: 0.37, blue: 0.66)))
                }

                Link(destination: URL(string: "zhiyaorecorder://stop")!) {
                    Label("停止", systemImage: "stop.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.red.opacity(0.88)))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.94, green: 0.96, blue: 0.99))
    }
}

@main
struct ZhiYaoWidgetBundle: WidgetBundle {
    var body: some Widget {
        ZhiYaoQuickWidget()
    }
}

struct ZhiYaoQuickWidget: Widget {
    let kind: String = "ZhiYaoQuickWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ZhiYaoProvider()) { entry in
            ZhiYaoWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("知遥录音 · 快速启动")
        .description("桌面一键开始或停止录音（配合后台守护使用）。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
