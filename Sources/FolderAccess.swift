import Foundation

/// Keep exactly one active scope per selected root while the library uses it.
/// Creating and resolving bookmarks can involve a system service or a drive,
/// so the library calls this on the scan worker, never on the UI thread.
final class FolderAccess: Sendable {
    let url: URL
    let bookmark: Data?
    private let scope: URL?

    init(_ folder: URL, saved: Data?) {
        var stale = false
        let restored = saved.flatMap {
            try? URL(
                resolvingBookmarkData: $0, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                relativeTo: nil, bookmarkDataIsStale: &stale)
        }
        let target = restored ?? folder
        scope = restored?.startAccessingSecurityScopedResource() == true ? restored : nil
        // Bookmark resolution can canonicalize /var to /private/var.
        // Keep the original spelling unless the directory actually moved.
        if restored != nil && target.path != folder.path && !FileManager.default.fileExists(atPath: folder.path)
        {
            url = URL(filePath: target.path, directoryHint: .isDirectory)
        } else {
            url = folder
        }
        if restored != nil && !stale {
            bookmark = saved
        } else if let info = try? target.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
            info.isDirectory == true, info.isSymbolicLink == false
        {
            // Also migrate existing path-only libraries. On unsupported
            // volumes keep the original path and any recoverable bookmark.
            bookmark =
                (try? target.bookmarkData(
                    options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                    includingResourceValuesForKeys: nil, relativeTo: nil)) ?? saved
        } else {
            bookmark = saved
        }
    }

    deinit { scope?.stopAccessingSecurityScopedResource() }
}
