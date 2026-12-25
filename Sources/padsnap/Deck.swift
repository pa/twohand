import AppKit
import PadKit
import SwiftUI
import UniformTypeIdentifiers

/// Squares the user chose, nine to a page. A square never moves by itself: removing one leaves a gap.
struct Deck: Equatable {
    static let size = 9
    private(set) var ids: [String] // "" is an empty square
    init(_ ids: [String]) { self.ids = ids; trim() }

    var pages: Int { max(1, (ids.count + Self.size - 1) / Self.size) }
    subscript(i: Int) -> String? {
        get { ids.indices.contains(i) && !ids[i].isEmpty ? ids[i] : nil }
        set {
            if let newValue, let old = ids.firstIndex(of: newValue) { ids[old] = "" } // each only once
            while ids.count <= i { ids.append("") }
            ids[i] = newValue ?? ""
            trim()
        }
    }

    mutating func swap(_ a: Int, _ b: Int) {
        while ids.count <= max(a, b) { ids.append("") }
        ids.swapAt(a, b)
        trim()
    }

    mutating func fill(_ new: [String]) {
        for id in new where !ids.contains(id) {
            if let free = ids.firstIndex(of: "") { ids[free] = id } else { ids.append(id) }
        }
    }

    private mutating func trim() { while ids.last == "" { ids.removeLast() } }
}

struct InstalledApp: Identifiable, Hashable {
    let id, name: String
    let url: URL
    var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }

    init?(url: URL) {
        guard let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        self.id = id; self.url = url
        name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    init?(id: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        self.init(url: url)
    }

    /// Every app in the usual folders, A to Z. Reads the disk, so call it off the main thread.
    static func all() -> [InstalledApp] {
        let fm = FileManager.default
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"].map { URL(fileURLWithPath: $0) }
        var urls = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        for f in folders {
            for u in (try? fm.contentsOfDirectory(at: f, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] {
                if u.pathExtension == "app" { urls.append(u) } else if u.hasDirectoryPath, u.lastPathComponent != "Utilities" {
                    urls += ((try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).filter { $0.pathExtension == "app" }
                }
            }
        }
        var seen = Set<String>()
        return urls.compactMap(InstalledApp.init(url:)).filter { seen.insert($0.id).inserted }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The first page before the user changes it: the Dock, then what is open.
    static func starters() -> [String] {
        let dock = (UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") as? [[String: Any]] ?? [])
            .compactMap { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String }
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier)
        var seen = Set<String>()
        return Array((dock + open).filter { seen.insert($0).inserted && NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }.prefix(Deck.size))
    }
}

/// The deck in Settings, in the same layout as on screen. Click a square to choose an app, drag it to move it.
struct DeckEditor: View {
    @ObservedObject private var settings = Settings.shared
    @State private var plugins = false
    @State private var page = 0
    @State private var choosing: Int?
    private var deck: Deck { plugins ? settings.deckPlugins : settings.deckApps }
    /// One more page than is in use, so there is always room.
    private var pages: Int { deck.pages + (deck.ids.count == deck.pages * Deck.size && !plugins ? 1 : 0) }

    var body: some View {
        VStack(spacing: 12) {
            Picker("Show", selection: $plugins) { Text("Apps").tag(false); Text("Plugins").tag(true) }
                .pickerStyle(.segmented).labelsHidden().frame(width: 200)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(134), spacing: 8), count: 3), spacing: 8) {
                ForEach(page * Deck.size..<(page + 1) * Deck.size, id: \.self) { square($0) }
            }
            .padding(10).frame(width: 440, height: 267) // the shape of the trackpad
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.separator) }
            HStack(spacing: 12) {
                Button { page -= 1 } label: { Image(systemName: "chevron.up") }.disabled(page == 0).accessibilityLabel("Previous page")
                Text("Page \(page + 1) of \(pages)").monospacedDigit().foregroundStyle(.secondary)
                Button { page += 1 } label: { Image(systemName: "chevron.down") }.disabled(page + 1 >= pages).accessibilityLabel("Next page")
            }
            .buttonStyle(.borderless)
        }
        .frame(maxWidth: .infinity)
        .onChange(of: plugins) { page = 0 }
        .onChange(of: pages) { page = min(page, pages - 1) }
    }

    private func square(_ i: Int) -> some View {
        let id = deck[i], app = plugins ? nil : id.flatMap(InstalledApp.init(id:)), feature = plugins ? settings.features.first { $0.id == id } : nil
        let name = app?.name ?? feature?.name
        return Button { if !plugins { choosing = i } } label: {
            VStack(spacing: 4) {
                Group {
                    if let app { Image(nsImage: app.icon).resizable().frame(width: 38, height: 38) }
                    else if let feature { Image(nsImage: feature.icon ?? NSImage()).renderingMode(.template).resizable().scaledToFit().frame(width: 28, height: 28) }
                    else if !plugins { Image(systemName: "plus").foregroundStyle(.tertiary) }
                    else { Color.clear }
                }
                .frame(width: 38, height: 38)
                if let name { Text(name).font(.caption).lineLimit(1) }
            }
            .padding(.horizontal, 8).frame(width: 134, height: 77)
            .background(.quaternary.opacity(name == nil ? 0.4 : 1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name ?? "Empty square")
        .draggable("\(plugins ? "p" : "a")\(i)")
        .dropDestination(for: String.self) { items, _ in
            guard let s = items.first, s.first == (plugins ? "p" : "a"), let from = Int(s.dropFirst()), from >= 0, from < 1000 else { return false }
            if plugins { settings.deckPlugins.swap(from, i) } else { settings.deckApps.swap(from, i) }
            return true
        }
        .popover(isPresented: Binding(get: { choosing == i }, set: { if !$0 { choosing = nil } })) {
            AppChooser(canRemove: id != nil) { settings.deckApps[i] = $0; choosing = nil }
        }
    }
}

private struct AppChooser: View {
    let canRemove: Bool
    let choose: (String?) -> Void
    @State private var apps: [InstalledApp] = []
    @State private var search = ""

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search apps", text: $search).textFieldStyle(.roundedBorder).padding(10)
                .onSubmit { if let first = found.first { choose(first.id) } }
            List(found) { app in
                Button { choose(app.id) } label: {
                    HStack { Image(nsImage: app.icon).resizable().frame(width: 20, height: 20); Text(app.name); Spacer() }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if canRemove { Button("Remove from Deck", role: .destructive) { choose(nil) }.padding(10) }
        }
        .frame(width: 260, height: 340)
        .task { apps = await Task.detached { InstalledApp.all() }.value }
    }

    private var found: [InstalledApp] { search.isEmpty ? apps : apps.filter { $0.name.localizedCaseInsensitiveContains(search) } }
}
