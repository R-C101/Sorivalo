import SwiftUI

/// Only links approved for this build belong in the app. An unpublished
/// project has no destination, so its actions are omitted entirely.
struct ProjectLinks {
    let repository: URL?
    let sponsorship: URL?

    static let current = ProjectLinks(info: Bundle.main.infoDictionary ?? [:])

    init(info: [String: Any]) {
        func url(_ key: String) -> URL? {
            guard let value = info[key] as? String, let url = URL(string: value),
                url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
                url.port == nil, url.query == nil, url.fragment == nil,
                url.pathComponents.dropFirst().allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
            else { return nil }
            return url
        }
        if let repo = url("SorivaloRepositoryURL"), repo.host == "github.com",
            repo.pathComponents.count == 3, repo.pathComponents[1] != "sponsors"
        {
            repository = repo
        } else {
            repository = nil
        }
        if let page = url("SorivaloSupportURL"),
            (page.host == "github.com" && page.pathComponents.count == 3
                && page.pathComponents[1] == "sponsors")
                || (["buymeacoffee.com", "www.buymeacoffee.com"].contains(page.host)
                    && page.pathComponents.count == 2)
        {
            sponsorship = page
        } else {
            sponsorship = nil
        }
    }
}

struct SupportView: View {
    let links: ProjectLinks
    let action: (Command) -> Void

    var body: some View {
        Section {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sorivalo").font(.custom("AvenirNext-Bold", size: 21))
                    Text("By Rishit Chugh").foregroundStyle(.secondary)
                }
                Spacer()
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                    as? String
                {
                    Text("Version \(version)").foregroundStyle(.secondary)
                }
            }
        }
        if links.repository != nil || links.sponsorship != nil {
            Section("Support Sorivalo") {
                if let url = links.repository {
                    Link(destination: url) { Label("Star on GitHub", systemImage: "star") }
                }
                if let url = links.sponsorship {
                    let github = url.host == "github.com"
                    Link(destination: url) {
                        Label(
                            github ? "Sponsor on GitHub" : "Buy me a coffee",
                            systemImage: github ? "heart" : "cup.and.saucer")
                    }
                }
            }
        }
        Section("Playback help") {
            Text(
                "Seeing only visuals? Open Timing to check for lyrics. For Apple Music or Spotify, check the selected player and Automation access in General."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Run welcome setup…") { action(.setup) }
            if let url = Bundle.main.url(forResource: "Quick Start", withExtension: "txt") {
                Button("Open the Quick Start guide") { NSWorkspace.shared.open(url) }
            }
        }
        Section("Credits") {
            LabeledContent("Design and development", value: "Rishit Chugh")
            HStack {
                Text("Timed lyrics")
                Spacer()
                Link("LRCLIB", destination: URL(string: "https://lrclib.net")!)
                Text("·").foregroundStyle(.secondary)
                Link("AMLL", destination: URL(string: "https://amll.dev")!)
            }
        }
    }
}
