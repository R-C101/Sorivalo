import Foundation

@MainActor
func testLibrary() async throws {
    let id = "RimlightLibrary-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: id)!
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appending(component: id, directoryHint: .isDirectory)
    let collection = root.appending(component: "Music", directoryHint: .isDirectory)
    let album = collection.appending(component: "Café", directoryHint: .isDirectory)
    let other = root.appending(component: "Music Two", directoryHint: .isDirectory)
    let alias = root.appending(component: "Alias", directoryHint: .isDirectory)
    try manager.createDirectory(at: album, withIntermediateDirectories: true)
    defer {
        try? manager.removeItem(at: root)
        defaults.removePersistentDomain(forName: id)
    }
    try manager.createDirectory(at: other, withIntermediateDirectories: true)
    for name in ["10 Finale.MP3", "2 Start.wav", ".secret.mp3", "cover.jpg", "2 Start.lrc"] {
        try Data().write(to: album.appending(component: name))
    }
    try Data().write(to: other.appending(component: "Frost.flac"))
    try manager.createSymbolicLink(at: alias, withDestinationURL: other)
    try manager.createSymbolicLink(at: collection.appending(component: "extra"), withDestinationURL: other)
    try manager.createSymbolicLink(
        at: album.appending(component: "link.wav"),
        withDestinationURL: other.appending(component: "Frost.flac"))

    func wait(_ library: MusicLibrary) async throws {
        for _ in 0..<300 {
            if !library.isFiltering && !library.isScanning { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        fatalError("Music library timed out")
    }

    let library = MusicLibrary(defaults: defaults)
    library.addFolders([collection, album, alias, collection])
    try await wait(library)
    expect(
        library.folders.count == 3 && library.incomplete == [alias],
        "deduplicate folders and skip a symlink root")
    expect(
        library.songs.map(\.lastPathComponent) == ["2 Start.wav", "10 Finale.MP3"],
        "recursive scan in track order ignores links, hidden files, sidecars and duplicate paths")

    library.removeFolder(alias)
    library.addFolders([other])
    try await wait(library)
    expect(
        library.songs.count == 3 && library.incomplete.isEmpty, "latest folder scan supersedes pending scans")
    let restored = MusicLibrary(defaults: defaults)
    try await wait(restored)
    expect(
        restored.folders == library.folders && restored.songs == library.songs,
        "rebuild library from remembered folders")
    restored.selectedFolder = collection
    try await wait(restored)
    expect(restored.songs.count == 2, "folder scope excludes similarly named siblings")
    restored.query = "frost"
    restored.query = "START"
    try await wait(restored)
    expect(restored.songs.map(\.lastPathComponent) == ["2 Start.wav"], "only the latest search wins")
    restored.query = "cafe"
    try await wait(restored)
    expect(restored.songs.count == 2, "diacritic-insensitive subfolder search")
    restored.query = ""
    restored.selectedFolder = other
    try Data().write(to: other.appending(component: "Rain.m4a"))
    restored.refresh()
    try await wait(restored)
    expect(restored.songs.count == 2, "rescan detects added files in the selected folder")
    restored.removeFolder(other)
    try await wait(restored)
    expect(
        restored.selectedFolder == nil && restored.songs.count == 2 && manager.fileExists(atPath: other.path),
        "removing a folder resets the filter without touching files")
    restored.removeFolder(collection)
    restored.removeFolder(album)
    expect(
        restored.songs.isEmpty && MusicLibrary(defaults: defaults).folders.isEmpty,
        "removing the last folder clears the index and remembered locations")
}
