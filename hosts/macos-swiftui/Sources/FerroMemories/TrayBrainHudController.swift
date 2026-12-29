import AppKit
import FerroMemoriesKit
import Foundation

/// Persistent macOS Menu-Bar Brain HUD (`NSStatusItem`) with 1-click Lens switcher, REM Sleep, and Airlock access.
@MainActor
final class TrayBrainHudController: NSObject {
    private let statusItem: NSStatusItem
    private weak var model: FerroMemoriesAppModel?
    private let openApp: () -> Void

    init(model: FerroMemoriesAppModel, openApp: @escaping () -> Void) {
        self.model = model
        self.openApp = openApp
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let btn = statusItem.button {
            btn.title = "FM"
            btn.toolTip = "FerroMemories Brain HUD"
            if let img = NSImage(systemSymbolName: "brain.head.profile", accessibilityDescription: "FerroMemories") {
                img.isTemplate = true
                btn.image = img
                btn.title = ""
            }
        }
        rebuildMenu()
    }

    func rebuildMenu() {
        guard let model else { return }
        let menu = NSMenu()
        let st = model.status

        let openItem = NSMenuItem(title: "Open FerroMemories", action: #selector(handleOpenApp), keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)

        let statusLine = NSMenuItem(title: "Brain: \(st.atomsCount) atoms (\(st.freshCount) fresh) · \(st.activeEmbedder)", action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())

        // 1-Click Context Lens Switcher
        let lensHeader = NSMenuItem(title: "Retrieval Context Lens", action: nil, keyEquivalent: "")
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

        let sleepItem = NSMenuItem(title: "Run REM Sleep Consolidation", action: #selector(handleSleep), keyEquivalent: "r")
        sleepItem.target = self
        menu.addItem(sleepItem)

        let airlockItem = NSMenuItem(title: "Synapse Airlock (\(st.airlockPendingCount) awaiting review)", action: #selector(handleOpenSynapse), keyEquivalent: "")
        airlockItem.target = self
        menu.addItem(airlockItem)

        let searchItem = NSMenuItem(title: "Hybrid Search & Debugger", action: #selector(handleOpenSearch), keyEquivalent: "k")
        searchItem.target = self
        menu.addItem(searchItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit FerroMemories", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func handleOpenApp() { openApp() }

    @objc private func handleSelectLens(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let lens = ContextLens(rawValue: raw) else { return }
        model?.selectLens(lens)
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
