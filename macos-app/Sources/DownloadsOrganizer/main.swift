import AppKit
import Foundation

final class DownloadsOrganizer {
    private let fileManager = FileManager.default
    private let queue = DispatchQueue(label: "downloads.organizer.queue")
    private var timer: DispatchSourceTimer?

    private let managedFolders: Set<String> = [
        "PDFs", "Images", "Videos", "Audio", "Archives", "Documents",
        "Spreadsheets", "Presentations", "Code", "Installers", "Others", "Folders"
    ]

    private let skipNames: Set<String> = [".ds_store", ".localized"]
    private let tempSuffixes: Set<String> = [".crdownload", ".download", ".part", ".tmp"]

    private let imageExts: Set<String> = [".jpg", ".jpeg", ".png", ".gif", ".bmp", ".tiff", ".tif", ".webp", ".heic", ".heif", ".svg", ".raw"]
    private let videoExts: Set<String> = [".mp4", ".mkv", ".avi", ".mov", ".wmv", ".flv", ".webm", ".m4v", ".3gp"]
    private let audioExts: Set<String> = [".mp3", ".wav", ".flac", ".aac", ".ogg", ".m4a"]
    private let archiveExts: Set<String> = [".zip", ".rar", ".7z", ".tar", ".gz", ".bz2", ".xz"]
    private let docExts: Set<String> = [".doc", ".docx", ".txt", ".rtf", ".md"]
    private let sheetExts: Set<String> = [".xls", ".xlsx", ".csv", ".ods"]
    private let presentationExts: Set<String> = [".ppt", ".pptx", ".key", ".odp"]
    private let codeExts: Set<String> = [".py", ".js", ".ts", ".java", ".c", ".cpp", ".h", ".cs", ".go", ".rs", ".html", ".css", ".json", ".xml", ".yaml", ".yml"]
    private let installerExts: Set<String> = [".dmg", ".pkg", ".exe", ".msi", ".deb", ".rpm", ".vsix"]

    var onLog: ((String) -> Void)?
    var onStateChange: ((Bool) -> Void)?

    var isRunning: Bool { timer != nil }

    private var downloadsURL: URL {
        fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    }

    func runOnce(completion: ((Int, Int) -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.organizeOnce()
            DispatchQueue.main.async {
                completion?(result.moved, result.scanned)
            }
        }
    }

    func start(interval: TimeInterval = 5) {
        guard timer == nil else { return }

        log("Watching \(downloadsURL.path) every \(Int(interval))s")
        log("Running initial organize pass...")

        runOnce { [weak self] moved, scanned in
            self?.log("Initial pass complete: moved \(moved) of \(scanned) scanned files")
        }

        let t = DispatchSource.makeTimerSource(queue: queue)
        var cycle = 0
        t.schedule(deadline: .now() + interval, repeating: interval)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            cycle += 1
            let result = self.organizeOnce()
            if result.moved > 0 {
                self.log("Cycle \(cycle): moved \(result.moved) of \(result.scanned) scanned files")
            } else {
                self.log("Cycle \(cycle): no changes (scanned \(result.scanned))")
            }
        }
        t.resume()
        timer = t
        onStateChange?(true)
    }

    func stop() {
        guard let t = timer else { return }
        t.cancel()
        timer = nil
        log("Stopped watcher")
        onStateChange?(false)
    }

    private func log(_ text: String) {
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        DispatchQueue.main.async {
            self.onLog?("[\(stamp)] \(text)")
        }
    }

    private func organizeOnce() -> (moved: Int, scanned: Int) {
        let folder = downloadsURL
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            log("Downloads folder not found: \(folder.path)")
            return (0, 0)
        }

        let keys: [URLResourceKey] = [.isDirectoryKey]
        guard let items = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: []) else {
            log("Could not read Downloads folder")
            return (0, 0)
        }

        var moved = 0
        var scanned = 0

        for item in items {
            let name = item.lastPathComponent
            let lowerName = name.lowercased()

            if skipNames.contains(lowerName) {
                continue
            }

            if managedFolders.contains(name) {
                continue
            }

            let values = try? item.resourceValues(forKeys: Set(keys))
            let isDirectory = values?.isDirectory ?? false

            if isDirectory {
                scanned += 1
                if moveFolder(item) {
                    moved += 1
                }
                continue
            }

            let ext = item.pathExtension.isEmpty ? "" : ".\(item.pathExtension.lowercased())"
            if tempSuffixes.contains(ext) {
                continue
            }

            scanned += 1
            if moveFile(item, ext: ext) {
                moved += 1
            }
        }

        return (moved, scanned)
    }

    private func destinationFolderName(for ext: String) -> String {
        if ext == ".pdf" { return "PDFs" }
        if imageExts.contains(ext) { return "Images" }
        if videoExts.contains(ext) { return "Videos" }
        if audioExts.contains(ext) { return "Audio" }
        if archiveExts.contains(ext) { return "Archives" }
        if docExts.contains(ext) { return "Documents" }
        if sheetExts.contains(ext) { return "Spreadsheets" }
        if presentationExts.contains(ext) { return "Presentations" }
        if codeExts.contains(ext) { return "Code" }
        if installerExts.contains(ext) { return "Installers" }
        return "Others"
    }

    private func moveFile(_ fileURL: URL, ext: String) -> Bool {
        let destinationFolder = downloadsURL.appendingPathComponent(destinationFolderName(for: ext), isDirectory: true)
        do {
            try fileManager.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
            let destinationURL = uniqueDestination(for: destinationFolder.appendingPathComponent(fileURL.lastPathComponent))
            try fileManager.moveItem(at: fileURL, to: destinationURL)
            log("Moved: \(fileURL.lastPathComponent) -> \(destinationFolder.lastPathComponent)/\(destinationURL.lastPathComponent)")
            return true
        } catch {
            log("Error moving \(fileURL.lastPathComponent): \(error.localizedDescription)")
            return false
        }
    }

    private func moveFolder(_ folderURL: URL) -> Bool {
        let targetBase = downloadsURL.appendingPathComponent("Folders", isDirectory: true)
        do {
            try fileManager.createDirectory(at: targetBase, withIntermediateDirectories: true)
            let destinationURL = uniqueDestination(for: targetBase.appendingPathComponent(folderURL.lastPathComponent, isDirectory: true))
            try fileManager.moveItem(at: folderURL, to: destinationURL)
            log("Moved: \(folderURL.lastPathComponent)/ -> Folders/\(destinationURL.lastPathComponent)/")
            return true
        } catch {
            log("Error moving folder \(folderURL.lastPathComponent): \(error.localizedDescription)")
            return false
        }
    }

    private func uniqueDestination(for original: URL) -> URL {
        if !fileManager.fileExists(atPath: original.path) {
            return original
        }

        let ext = original.pathExtension
        let baseName = ext.isEmpty ? original.lastPathComponent : String(original.lastPathComponent.dropLast(ext.count + 1))
        let parent = original.deletingLastPathComponent()

        var count = 1
        while true {
            let candidateName: String
            if ext.isEmpty {
                candidateName = "\(baseName) (\(count))"
            } else {
                candidateName = "\(baseName) (\(count)).\(ext)"
            }

            let candidate = parent.appendingPathComponent(candidateName, isDirectory: false)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            count += 1
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let organizer = DownloadsOrganizer()

    private var window: NSWindow!
    private var statusLabel: NSTextField!
    private var startStopButton: NSButton!
    private var runOnceButton: NSButton!
    private var logView: NSTextView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildUI()
        bindOrganizer()
    }

    func applicationWillTerminate(_ notification: Notification) {
        organizer.stop()
    }

    private func bindOrganizer() {
        organizer.onLog = { [weak self] line in
            self?.appendLog(line)
        }

        organizer.onStateChange = { [weak self] running in
            self?.statusLabel.stringValue = running ? "Status: Running" : "Status: Stopped"
            self?.startStopButton.title = running ? "Stop" : "Start"
            self?.runOnceButton.isEnabled = !running
        }

        organizer.onStateChange?(false)
        appendLog("Ready. Target folder: \(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path)")
    }

    private func buildUI() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 500),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "Downloads Organizer"
        window.makeKeyAndOrderFront(nil)

        let root = NSView(frame: window.contentView?.bounds ?? .zero)
        root.autoresizingMask = [.width, .height]
        window.contentView = root

        statusLabel = NSTextField(labelWithString: "Status: Stopped")
        statusLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)

        startStopButton = NSButton(title: "Start", target: self, action: #selector(toggleStartStop))
        runOnceButton = NSButton(title: "Run Once", target: self, action: #selector(runOnceNow))
        let clearButton = NSButton(title: "Clear Logs", target: self, action: #selector(clearLogs))

        let controls = NSStackView(views: [statusLabel, startStopButton, runOnceButton, clearButton])
        controls.orientation = .horizontal
        controls.spacing = 10
        controls.alignment = .centerY

        logView = NSTextView(frame: .zero)
        logView.isEditable = false
        logView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

        let scroll = NSScrollView(frame: .zero)
        scroll.hasVerticalScroller = true
        scroll.documentView = logView

        let layout = NSStackView(views: [controls, scroll])
        layout.orientation = .vertical
        layout.spacing = 12
        layout.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(layout)

        NSLayoutConstraint.activate([
            layout.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            layout.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            layout.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            layout.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 360)
        ])
    }

    @objc private func toggleStartStop() {
        if organizer.isRunning {
            organizer.stop()
        } else {
            organizer.start(interval: 5)
        }
    }

    @objc private func runOnceNow() {
        statusLabel.stringValue = "Status: Running once..."
        runOnceButton.isEnabled = false
        organizer.runOnce { [weak self] moved, scanned in
            self?.appendLog("One-time run complete: moved \(moved) of \(scanned) scanned files")
            self?.statusLabel.stringValue = "Status: Stopped"
            self?.runOnceButton.isEnabled = true
        }
    }

    @objc private func clearLogs() {
        logView.string = ""
    }

    private func appendLog(_ line: String) {
        let text = line + "\n"
        logView.textStorage?.append(NSAttributedString(string: text))
        logView.scrollToEndOfDocument(nil)
    }
}

@main
struct DownloadsOrganizerMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.activate(ignoringOtherApps: true)
        app.run()
    }
}
