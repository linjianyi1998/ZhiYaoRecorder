import SwiftUI

struct RecycleBinView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: RecordingStore

    var body: some View {
        NavigationStack {
            List {
                if store.trashedItems.isEmpty {
                    Text("回收站为空")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(store.trashedItems) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                                .font(.headline)
                            Text("\(item.formattedDate) · \(item.format.uppercased()) · \(item.formattedDuration)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.permanentlyDelete(item)
                            } label: {
                                Label("彻底删除", systemImage: "trash.slash")
                            }
                            Button {
                                store.restoreItem(item)
                            } label: {
                                Label("恢复", systemImage: "arrow.uturn.backward")
                            }
                            .tint(.green)
                        }
                    }
                }
            }
            .navigationTitle("回收站")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !store.trashedItems.isEmpty {
                        Button("清空", role: .destructive) {
                            store.emptyTrash()
                        }
                    }
                }
            }
        }
    }
}
