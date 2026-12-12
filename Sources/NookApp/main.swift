import AppKit
import SwiftUI
import Foundation
import NookCore

@MainActor
final class NookAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let idx = CommandLine.arguments.firstIndex(of: "--render-screenshots"),
           idx + 1 < CommandLine.arguments.count {
            let outDir = URL(fileURLWithPath: CommandLine.arguments[idx + 1], isDirectory: true)
            renderScreenshots(to: outDir)
            NSApp.terminate(nil)
            return
        }

        if let bundleID = Bundle.main.bundleIdentifier {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            if running.count > 1 {
                NSApp.terminate(nil)
                return
            }
        }

        NookCoordinator.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NookCoordinator.shared.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func renderScreenshots(to outDir: URL) {
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        L10n.shared.setLanguage(.en)

        let captures: [(String, GitHubSubTab, Bool)] = [
            ("drawer_inbox.png", .inbox, false),
            ("drawer_activity.png", .activity, false),
            ("drawer_workflows.png", .workflows, false)
        ]

        let size = NSSize(width: 424, height: 576)
        for (filename, tab, showSettings) in captures {
            let coord = NookCoordinator.makeDemoCoordinator(tab: tab, showSettings: showSettings)
            let root = NookDrawerView(coordinator: coord)
                .frame(width: size.width, height: size.height)
                .background(Color(red: 0.09, green: 0.10, blue: 0.13))
                .environment(\.colorScheme, .dark)

            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.wantsLayer = true

            let win = NSWindow(
                contentRect: NSRect(x: -2400, y: -2400, width: size.width, height: size.height),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.isOpaque = false
            win.backgroundColor = .clear
            win.appearance = NSAppearance(named: .darkAqua)
            win.contentView = hosting
            win.orderFront(nil)

            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            hosting.layoutSubtreeIfNeeded()

            let scale: CGFloat = 2.0
            let pw = Int(hosting.bounds.width * scale)
            let ph = Int(hosting.bounds.height * scale)
            if let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pw,
                pixelsHigh: ph,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) {
                rep.size = hosting.bounds.size
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                if let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: outDir.appendingPathComponent(filename))
                }
            }
            win.orderOut(nil)
            win.close()
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = NookAppDelegate()
app.delegate = delegate
app.run()
