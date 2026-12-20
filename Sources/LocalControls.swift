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
    let queue: LocalQueue
    let action: (Command) -> Void
    @State private var open = false

    var body: some View {
        Button {
            open.toggle()
        } label: {
            Image(systemName: "list.bullet").frame(width: 24, height: 30)
        }.accessibilityLabel("Play queue").help("Play queue")
            .popover(isPresented: $open, arrowEdge: .top) {
                QueueList(queue: queue) { command in
                    open = false
                    action(command)
                }
            }
    }
}

private struct QueueList: View {
    let queue: LocalQueue
    let action: (Command) -> Void
    @State private var selected = 0
    @State private var files: [URL] = []

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Play queue").font(.headline)
                Spacer()
                Button("Library…") { action(.library) }
                Button("Open files…") { action(.openAudio) }
            }
            ScrollViewReader { scroll in
                List(files.indices, id: \.self) { index in
                    Button {
                        action(.file(index))
                    } label: {
                        HStack {
                            Image(systemName: "waveform").opacity(index == selected ? 1 : 0)
                            Text(files[index].deletingPathExtension().lastPathComponent).lineLimit(1)
                            Spacer()
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).id(index)
                }
                .onChange(of: selected) { _, index in scroll.scrollTo(index, anchor: .center) }
                .overlay {
                    if files.isEmpty { Text("Choose a song from your library.").foregroundStyle(.secondary) }
                }
            }
        }
        .frame(width: 330, height: 320).padding()
        .onReceive(queue.$urls) { files = $0 }
        .onReceive(queue.$index) { selected = $0 }
    }
}
