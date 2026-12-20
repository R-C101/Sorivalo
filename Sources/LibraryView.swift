import SwiftUI

struct LibraryView: View {
    @ObservedObject var library: MusicLibrary
    let queue: LocalQueue
    let chooseFolders: () -> Void
    let play: ([URL], Int) -> Void
    @State private var current: URL?

    var body: some View {
        Group {
            if library.folders.isEmpty {
                ContentUnavailableView {
                    Label("Your music library", systemImage: "music.note.house")
                } description: {
                    Text(
                        "Choose a folder to browse and play music from this Mac. Sorivalo remembers your folders and leaves the files where they are."
                    )
                    .frame(maxWidth: 350)
                } actions: {
                    Button("Add Music Folder…", action: chooseFolders).buttonStyle(.borderedProminent)
                }
            } else {
                HStack(spacing: 0) {
                    sidebar.frame(width: 192)
                    Divider()
                    browser
                }
            }
        }
        .frame(minWidth: 590, maxWidth: .infinity, minHeight: 360, maxHeight: .infinity)
        // The scrubber's position changes several times per second. Rebuild the
        // browser only when the selected song actually changes.
        .onReceive(
            queue.$urls.combineLatest(queue.$index).map { urls, i in
                urls.indices.contains(i) ? urls[i] : nil
            }.removeDuplicates()
        ) { current = $0 }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    folderRow(nil)
                    Text("Folders").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.top, 14).padding(.horizontal, 8)
                    ForEach(library.folders, id: \.self) { folder in
                        folderRow(folder)
                    }
                }.padding(10)
            }
            Divider()
            HStack {
                Button(action: chooseFolders) { Label("Add Folder…", systemImage: "plus") }
                Spacer()
                Button(action: library.refresh) { Image(systemName: "arrow.clockwise") }
                    .help("Scan all folders for changes").accessibilityLabel("Refresh folders")
                    .disabled(library.isScanning)
            }.buttonStyle(.borderless).padding(13)
        }.background(.regularMaterial)
    }

    private func folderRow(_ folder: URL?) -> some View {
        let selected = library.selectedFolder == folder
        return HStack(spacing: 2) {
            Button {
                library.selectedFolder = folder
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: folder == nil ? "music.note.list" : "folder")
                        .frame(width: 18)
                    Text(folder?.lastPathComponent ?? "All Songs")
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if let folder, library.incomplete.contains(folder) {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.yellow)
                    }
                }.frame(height: 30).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            if let folder {
                Menu {
                    Text(folder.path)
                    Button("Remove from Library") { library.removeFolder(folder) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Folder options")
            }
        }
        .padding(.horizontal, 8)
        .background(.white.opacity(selected ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 6))
        .help(folder?.path ?? "Show songs from every folder")
    }

    private var browser: some View {
        let songs = library.songs
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search files and folders", text: $library.query).textFieldStyle(.plain)
                    if !library.query.isEmpty {
                        Button {
                            library.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search")
                    }
                }.padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
                Button {
                    play(songs, 0)
                } label: {
                    Label("Play All", systemImage: "play.fill")
                }.disabled(songs.isEmpty || library.isFiltering).buttonStyle(.borderedProminent)
                    .help("Play the songs shown below")
            }.padding(14)
            Divider()
            if songs.isEmpty {
                if library.isScanning || library.isFiltering {
                    ProgressView("Finding music…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if !library.query.isEmpty {
                    ContentUnavailableView.search(text: library.query)
                } else {
                    ContentUnavailableView(
                        "No songs found", systemImage: "music.note",
                        description: Text("Add a folder with audio files such as MP3, WAV or FLAC."))
                }
            } else {
                List(songs, id: \.self) { url in
                    Button {
                        if let i = songs.firstIndex(of: url) { play(songs, i) }
                    } label: {
                        songRow(url)
                    }
                    .buttonStyle(.plain).help("Play \(url.path)")
                    .contextMenu {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                }.listStyle(.plain).disabled(library.isFiltering)
            }
            Divider()
            HStack(spacing: 8) {
                if library.isScanning {
                    ProgressView().controlSize(.small)
                    Text("Scanning folders…")
                } else if !library.incomplete.isEmpty {
                    Text("Some folders couldn’t be read. Check access or reconnect the drive, then refresh.")
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(songs.count == 1 ? "1 song" : "\(songs.count) songs")
                }
                Spacer(minLength: 0)
            }.foregroundStyle(.secondary).font(.callout).padding(13)
        }
    }

    private func songRow(_ url: URL) -> some View {
        HStack(spacing: 12) {
            Image(systemName: current == url ? "waveform" : "play.fill")
                .foregroundStyle(current == url ? SwiftUI.Color.accentColor : .secondary)
                .frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(url.deletingPathExtension().lastPathComponent).font(.body.weight(.medium))
                Text(url.deletingLastPathComponent().lastPathComponent).font(.callout).foregroundStyle(
                    .secondary)
            }.lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(url.pathExtension.uppercased()).font(.caption.monospaced()).foregroundStyle(.secondary)
        }.padding(.vertical, 5).padding(.horizontal, 6).contentShape(Rectangle())
    }
}
