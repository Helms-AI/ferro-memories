import AppKit
import FerroMemoriesKit
import Foundation

/// Persistent macOS Menu-Bar Brain HUD (`NSStatusItem`) using bundled brand SVG icons,
/// 1-click Lens switcher, Sync, REM Sleep, Airlock access, and Tray-Only window toggle.
@MainActor
final class TrayBrainHudController: NSObject {
    private let statusItem: NSStatusItem
    private weak var model: FerroMemoriesAppModel?
    private let openApp: () -> Void
    private let hideApp: () -> Void

    private lazy var idleImage: NSImage? = loadBundledTrayImage(name: "tray-idle", isTemplate: true)
    private lazy var activeImage: NSImage? = loadBundledTrayImage(name: "tray-active", isTemplate: false)

    init(
        model: FerroMemoriesAppModel,
        openApp: @escaping () -> Void,
        hideApp: @escaping () -> Void
    ) {
        self.model = model
        self.openApp = openApp
        self.hideApp = hideApp
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        updateIcon(isActive: model.isTrayActive)
        rebuildMenu()
    }

    func updateIcon(isActive: Bool) {
        guard let btn = statusItem.button else { return }
        btn.toolTip = BuildIdentity.name
        if let img = isActive ? activeImage : idleImage {
            btn.image = img
            btn.title = ""
        } else if let fallback = NSImage(systemSymbolName: "brain", accessibilityDescription: BuildIdentity.name) {
            fallback.isTemplate = true
            btn.image = fallback
            btn.title = ""
        } else {
            btn.title = "FM"
        }
    }

    func rebuildMenu() {
        guard let model else { return }
        updateIcon(isActive: model.isTrayActive)

        let menu = NSMenu()
        let status = model.status
        let shown = MenuBarPresentation(
            memories: status.atomsCount, outdated: status.driftedCount + status.orphanedCount,
            toReview: status.airlockPendingCount, isReading: model.isSyncing
        )

        let openItem = NSMenuItem(title: "Open FerroMemories", action: #selector(handleOpenApp), keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)

        if NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeKey }) {
            let hideItem = NSMenuItem(title: "Hide window", action: #selector(handleHideApp), keyEquivalent: "h")
            hideItem.target = self
            menu.addItem(hideItem)
        }

        let statusLine = NSMenuItem(
            title: shown.status,
            action: nil,
            keyEquivalent: ""
        )
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())

        let lensHeader = NSMenuItem(title: "Look in", action: nil, keyEquivalent: "")
        lensHeader.isEnabled = false
        menu.addItem(lensHeader)

        for lens in [ContextLens.auto, .repoOnly, .allWork, .isolated] {
            let item = NSMenuItem(title: lens.displayName, action: #selector(handleSelectLens(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = lens.rawValue
            item.state = (model.activeLens == lens) ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let syncItem = NSMenuItem(title: shown.read, action: #selector(handleSyncNow), keyEquivalent: "s")
        syncItem.target = self
        syncItem.isEnabled = !model.isSyncing
        menu.addItem(syncItem)

        let sleepItem = NSMenuItem(title: "Sleep now", action: #selector(handleSleep), keyEquivalent: "r")
        sleepItem.target = self
        menu.addItem(sleepItem)

        let airlockItem = NSMenuItem(title: shown.review, action: #selector(handleOpenSynapse), keyEquivalent: "")
        airlockItem.target = self
        menu.addItem(airlockItem)

        let searchItem = NSMenuItem(title: "Search", action: #selector(handleOpenSearch), keyEquivalent: "k")
        searchItem.target = self
        menu.addItem(searchItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit FerroMemories", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func loadBundledTrayImage(name: String, isTemplate: Bool) -> NSImage? {
        let url = Bundle.module.url(forResource: name, withExtension: "svg")
            ?? Bundle.main.url(forResource: name, withExtension: "svg")
        guard let url, let img = NSImage(contentsOf: url) else { return nil }
        img.size = NSSize(width: 18, height: 18)
        img.isTemplate = isTemplate
        return img
    }

    @objc private func handleOpenApp() { openApp() }

    @objc private func handleHideApp() { hideApp() }

    @objc private func handleSelectLens(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let lens = ContextLens(rawValue: raw) else { return }
        model?.selectLens(lens)
        rebuildMenu()
    }

    @objc private func handleSyncNow() {
        model?.syncHarnessesNow()
        rebuildMenu()
    }

    @objc private func handleSleep() {
        model?.triggerRemSleep()
        rebuildMenu()
    }

    @objc private func handleOpenSynapse() {
        model?.selectPillar(.synapse)
        openApp()
    }

    @objc private func handleOpenSearch() {
        model?.selectPillar(.search)
        openApp()
    }

    @objc private func handleQuit() {
        model?.shutdown()
        NSApp.terminate(nil)
    }
}
