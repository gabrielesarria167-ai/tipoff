import CryptoKit
import SwiftUI

/// Finds the newest release on GitHub and, when asked, puts it in this app's place and opens it again.
@MainActor @Observable final class Updater {
    struct Release: Decodable {
        struct Asset: Decodable { let name: String, digest: String?, browser_download_url: URL }
        let tag_name: String, assets: [Asset]
        var version: String { String(tag_name.trimmingPrefix("v")) }
        func newer(than other: String) -> Bool { version.compare(other, options: .numeric) == .orderedDescending }
    }
    struct Failure: Error {}
    nonisolated static let feed = URL(string: "https://api.github.com/repos/gabrielesarria167-ai/tipoff/releases/latest")!
    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    /// A build from Xcode must not be replaced by a release.
    static let works = Store.inside != nil

    private(set) var new: Release?
    private(set) var busy = false
    init(_ new: Release? = nil) { self.new = new }

    /// Looks at launch and then every hour.
    func start() {
        guard Self.works else { return }
        Task { while true { _ = await check(); try? await Task.sleep(for: .seconds(3600)) } }
    }

    /// False when GitHub could not be reached.
    private func check() async -> Bool {
        let fresh = URLRequest(url: Self.feed, cachePolicy: .reloadIgnoringLocalCacheData)
        guard let (raw, _) = try? await URLSession.shared.data(for: fresh), let latest = try? JSONDecoder().decode(Release.self, from: raw) else { return false }
        new = latest.newer(than: Self.current) ? latest : nil
        return true
    }

    /// The answer to "Check for Updates…" in the app's menu.
    func ask() async {
        let reached = await check()
        if let new {
            if Self.alert("Tipoff \(new.version) is available", "You have \(Self.current). Tipoff closes and opens again by itself.", "Update", "Not Now") { await update() }
        } else if reached {
            _ = Self.alert("You have the newest version", "Tipoff \(Self.current)", "OK")
        } else {
            _ = Self.alert("Could not check for updates", "Check your connection and try again.", "OK")
        }
    }

    func update() async {
        guard let new, !busy else { return }
        busy = true; defer { busy = false }
        do {
            let app = Bundle.main.bundleURL
            try await Self.install(new, over: app)
            let opener = Process()
            opener.executableURL = URL(fileURLWithPath: "/bin/sh")
            opener.arguments = ["-c", #"while kill -0 "$0" 2>/dev/null; do sleep 0.1; done; open -n "$1""#, "\(ProcessInfo.processInfo.processIdentifier)", app.path]
            try opener.run()
            NSApp.terminate(nil)
        } catch {
            if Self.alert("Tipoff could not be updated", "The version you have still works. You can download the new one from the Tipoff page and drag it into Applications.", "Open the Page", "Not Now") {
                NSWorkspace.shared.open(URL(string: "https://gabrielesarria167-ai.github.io/tipoff/")!)
            }
        }
    }

    private nonisolated static func install(_ release: Release, over app: URL) async throws {
        guard let asset = release.assets.first(where: { $0.name == "Tipoff.dmg" }), let digest = asset.digest else { throw Failure() }
        let (file, _) = try await URLSession.shared.download(from: asset.browser_download_url)
        let files = FileManager.default
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: work) }
        let image = work.appending(path: "Tipoff.dmg"), disk = work.appending(path: "disk"), new = work.appending(path: "Tipoff.app")
        try files.moveItem(at: file, to: image)
        // shortcut: trusts whatever this GitHub account releases, as the first download does; sign the releases with a key of their own if others can publish too
        guard "sha256:" + SHA256.hash(data: try Data(contentsOf: image)).map({ String(format: "%02x", $0) }).joined() == digest else { throw Failure() }
        try run("/usr/bin/hdiutil", "attach", "-quiet", "-nobrowse", "-readonly", "-mountpoint", disk.path, image.path)
        defer { try? run("/usr/bin/hdiutil", "detach", "-quiet", "-force", disk.path) }
        try run("/usr/bin/ditto", disk.appending(path: "Tipoff.app").path, new.path)
        try run("/usr/bin/codesign", "--verify", "--deep", "--strict", new.path)
        guard let inside = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist")), inside["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              inside["CFBundleShortVersionString"] as? String == release.version else { throw Failure() }
        // without the old app's metadata: a download's "blocked" mark would come back with it
        _ = try files.replaceItemAt(app, withItemAt: new, options: .usingNewMetadataOnly)
    }
    private nonisolated static func run(_ tool: String, _ arguments: String...) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Failure() }
    }

    /// True for the first button.
    private static func alert(_ title: String, _ text: String, _ buttons: String...) -> Bool {
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        buttons.forEach { a.addButton(withTitle: $0) }
        NSApp.activate()
        return a.runModal() == .alertFirstButtonReturn
    }
}
