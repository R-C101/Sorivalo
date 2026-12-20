import Combine
import Foundation

/// Only explicitly chosen folders persist. Play queues and the index of songs
/// can be rebuilt without modifying the user's files.
@MainActor
final class MusicLibrary: ObservableObject {
    @Published private(set) var folders: [URL]
    @Published private(set) var songs = [URL]()
    @Published private(set) var incomplete = Set<URL>()
    @Published private(set) var isScanning = false
    @Published private(set) var isFiltering = false
    @Published var selectedFolder: URL? { didSet { filter() } }
    @Published var query = "" { didSet { filter(debounce: true) } }

    private let defaults: UserDefaults
    private static let key = "musicFolders"
    private static let bookmarkKey = "musicFolderBookmarks"
    private var grants = [URL: FolderAccess]()
    private var index = FolderScan()
    private var scanTask: Task<Void, Never>?
    private var filterTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        folders = (defaults.stringArray(forKey: Self.key) ?? []).map {
            URL(filePath: $0, directoryHint: .isDirectory)
        }
        if !folders.isEmpty { refresh() }
    }

    deinit {
        scanTask?.cancel()
        filterTask?.cancel()
    }

    func addFolders(_ urls: [URL]) {
        var updated = folders
        for url in urls where url.isFileURL {
            let folder = URL(filePath: url.standardized.path, directoryHint: .isDirectory)
            if !updated.contains(folder) { updated.append(folder) }
        }
        folders = updated
        query = ""
        selectedFolder = nil
        saveFolders()
    }

    func removeFolder(_ url: URL) {
        folders.removeAll { $0 == url }
        if selectedFolder == url { selectedFolder = nil }
        saveFolders()
    }

    private func saveFolders() {
        defaults.set(folders.map(\.path), forKey: Self.key)
        let retained = Set(folders.map(\.path))
        grants = grants.filter { retained.contains($0.key.path) }
        let saved = defaults.dictionary(forKey: Self.bookmarkKey) ?? [:]
        defaults.set(saved.filter { retained.contains($0.key) }, forKey: Self.bookmarkKey)
        // Don't expose removed folders while their replacements are scanning.
        index = FolderScan()
        songs = []
        incomplete = []
        refresh()
    }

    func refresh() {
        scanTask?.cancel()
        filterTask?.cancel()
        isFiltering = false
        isScanning = !folders.isEmpty
        guard isScanning else { return }
        let saved = defaults.dictionary(forKey: Self.bookmarkKey) as? [String: Data] ?? [:]
        scanTask = Task.detached(priority: .utility) { [weak self, folders] in
            var resolved = [FolderAccess]()
            var seen = Set<URL>()
            for folder in folders {
                guard !Task.isCancelled else { return }
                let access = FolderAccess(folder, saved: saved[folder.path])
                if seen.insert(access.url).inserted { resolved.append(access) }
            }
            // Persist grants before a potentially long recursive scan.
            await self?.remember(resolved)
            guard let result = FolderScan.read(resolved.map(\.url)) else { return }
            await self?.publish(result)
        }
    }

    private func remember(_ access: [FolderAccess]) {
        guard !Task.isCancelled else { return }
        grants = Dictionary(uniqueKeysWithValues: access.map { ($0.url, $0) })
        let updated = access.map(\.url)
        if folders != updated {
            folders = updated
            defaults.set(folders.map(\.path), forKey: Self.key)
            if let selectedFolder, !updated.contains(selectedFolder) { self.selectedFolder = nil }
        }
        var bookmarks = [String: Data]()
        for grant in access { bookmarks[grant.url.path] = grant.bookmark }
        defaults.set(bookmarks, forKey: Self.bookmarkKey)
    }

    private func publish(_ result: FolderScan) {
        guard !Task.isCancelled else { return }
        index = result
        incomplete = result.incomplete
        isScanning = false
        filter()
    }

    /// Search a snapshot off the main thread. The audio player keeps its
    /// original queue when a search, rescan or folder change replaces this list.
    private func filter(debounce: Bool = false) {
        filterTask?.cancel()
        guard !index.entries.isEmpty else {
            songs = []
            isFiltering = false
            return
        }
        isFiltering = true
        let prefix = selectedFolder.map { index.prefixes[$0] ?? $0.path + "/" }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        filterTask = Task.detached(priority: .userInitiated) { [weak self, index] in
            if debounce { try? await Task.sleep(for: .milliseconds(130)) }
            var matches = [URL]()
            for entry in index.entries {
                if Task.isCancelled { return }
                if let prefix, !entry.path.hasPrefix(prefix) { continue }
                if !term.isEmpty && !entry.searchText.localizedStandardContains(term) { continue }
                matches.append(entry.url)
            }
            await self?.show(matches)
        }
    }

    private func show(_ matches: [URL]) {
        guard !Task.isCancelled else { return }
        songs = matches
        isFiltering = false
    }
}

private struct SongPath {
    let url: URL
    let path: String
    let searchText: String
}

private struct FolderScan {
    var entries = [SongPath]()
    var prefixes = [URL: String]()
    var incomplete = Set<URL>()

    static func read(_ folders: [URL]) -> FolderScan? {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey]
        var result = FolderScan()
        var seen = Set<URL>()
        for folder in folders {
            guard !Task.isCancelled else { return nil }
            // Check chosen roots as well as their descendants, including when
            // a saved folder was replaced by a link while the app was closed.
            guard let root = try? folder.resourceValues(forKeys: keys),
                root.isDirectory == true, root.isSymbolicLink == false,
                let files = manager.enumerator(
                    at: folder, includingPropertiesForKeys: Array(keys),
                    options: [.skipsHiddenFiles, .skipsPackageDescendants],
                    errorHandler: { _, _ in
                        result.incomplete.insert(folder)
                        return !Task.isCancelled
                    })
            else {
                result.incomplete.insert(folder)
                continue
            }
            // FileManager may return canonical paths such as /private/var
            // even when the user's folder is spelled /var.
            guard let resolved = realpath(folder.path, nil) else {
                result.incomplete.insert(folder)
                continue
            }
            defer { free(resolved) }
            let canonical = URL(filePath: String(cString: resolved), directoryHint: .isDirectory)
            result.prefixes[folder] = canonical.path == "/" ? "/" : canonical.path + "/"
            let parent = canonical.deletingLastPathComponent().path
            for case let url as URL in files {
                guard !Task.isCancelled else { return nil }
                guard LocalMetadata.accepts(url),
                    let info = try? url.resourceValues(forKeys: keys),
                    info.isRegularFile == true, info.isSymbolicLink == false,
                    seen.insert(url).inserted
                else { continue }
                let path = url.path
                result.entries.append(
                    SongPath(url: url, path: path, searchText: String(path.dropFirst(parent.count))))
            }
        }
        do {
            try result.entries.sort {
                try Task.checkCancellation()
                return $0.path.localizedStandardCompare($1.path) == .orderedAscending
            }
        } catch { return nil }
        return result
    }
}
