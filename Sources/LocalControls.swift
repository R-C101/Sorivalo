import SwiftUI

/// Keep transport updates in this small view so the style gallery and menus
/// don't rebuild as the file plays. Only seek once, when the drag finishes.
struct FileScrubber: View {
    @ObservedObject var queue: LocalQueue
    let action: (Command) -> Void
    @State private var dragTime: Double?

    var body: some View {
        if queue.duration > 0 {
            HStack(spacing: 9) {
                Text(timestamp(dragTime ?? queue.position))
                Slider(
                    value: Binding(get: { dragTime ?? queue.position }, set: { dragTime = $0 }),
                    in: 0...max(0.01, queue.duration),
                    onEditingChanged: { moving in
                        if !moving, let time = dragTime {
                            action(.seek(time))
                            dragTime = nil
                        }
                    }
                )
                .controlSize(.small)
                .accessibilityLabel("Song position")
                Text(timestamp(queue.duration))
            }
            .monospacedDigit().font(.system(size: 11, weight: .medium))
            .frame(width: 328, height: 27).padding(.horizontal, 14)
            .background(.black.opacity(0.55), in: Capsule())
            .onChange(of: queue.current) { _, _ in dragTime = nil }
        }
    }
}

struct QueueMenu: View {
    @ObservedObject var queue: LocalQueue
    let action: (Command) -> Void
    var body: some View {
        Menu {
            Button("Open audio files…") { action(.openAudio) }
            if !queue.urls.isEmpty {
                Divider()
                ForEach(queue.urls.indices, id: \.self) { i in
                    Button {
                        action(.file(i))
                    } label: {
                        let name = queue.urls[i].deletingPathExtension().lastPathComponent
                        if i == queue.index { Label(name, systemImage: "checkmark") } else { Text(name) }
                    }
                }
            }
        } label: {
            Image(systemName: "list.bullet").frame(width: 24, height: 30)
        }.accessibilityLabel("Play queue").menuStyle(.borderlessButton).fixedSize()
    }
}
