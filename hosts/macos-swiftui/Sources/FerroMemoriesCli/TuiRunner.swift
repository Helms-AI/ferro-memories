import Darwin
import FerroMemoriesKit
import Foundation

/// Real interactive terminal UI using POSIX raw `termios` and ANSI alternate screen buffer.
/// Automatically falls back to clean non-interactive summary when stdin/stdout is not a TTY.
public final class TuiRunner {
    private enum Tab: Int, CaseIterable {
        case search = 0
        case airlock = 1
        case status = 2

        var title: String {
            switch self {
            case .search: return "1:Search"
            case .airlock: return "2:Airlock"
            case .status: return "3:Status"
            }
        }
    }

    private let store: BrainStore
    private let dispatcher: CommandDispatcher
    private var originalTermios = termios()
    private var rawModeEnabled = false

    private var activeTab: Tab = .search
    private var searchQuery: String = ""
    private var editingSearch: Bool = false
    private var selectedIndex: Int = 0
    private var statusMessage: String = "Press / search · Tab switch · l lens · r refresh · q quit"
    private var shouldQuit: Bool = false

    private static let lenses: [ContextLens] = [.auto, .repoOnly, .allWork, .isolated]

    public init(store: BrainStore, dispatcher: CommandDispatcher) {
        self.store = store
        self.dispatcher = dispatcher
    }

    public static var isInteractiveTTY: Bool {
        isatty(STDIN_FILENO) != 0 && isatty(STDOUT_FILENO) != 0
    }

    public func run() {
        guard Self.isInteractiveTTY else {
            let st = store.statusSnapshot()
            print("FerroMemories v\(st.version) | Atoms: \(st.atomsCount) (\(st.freshCount) fresh) | Lens: \(st.activeLens) | Embedder: \(st.activeEmbedder) | Airlock: \(st.airlockPendingCount) pending")
            return
        }

        enableRawMode()
        writeRaw("\u{1b}[?1049h\u{1b}[?25l")
        defer {
            writeRaw("\u{1b}[?25h\u{1b}[?1049l")
            disableRawMode()
        }

        while !shouldQuit {
            render()
            handleKey()
        }
    }

    private func enableRawMode() {
        guard tcgetattr(STDIN_FILENO, &originalTermios) == 0 else { return }
        var raw = originalTermios
        raw.c_iflag &= ~UInt(BRKINT | ICRNL | INPCK | ISTRIP | IXON)
        raw.c_oflag &= ~UInt(OPOST)
        raw.c_cflag |= UInt(CS8)
        raw.c_lflag &= ~UInt(ECHO | ICANON | IEXTEN | ISIG)
        withUnsafeMutableBytes(of: &raw.c_cc) { buf in
            buf[Int(VMIN)] = 0
            buf[Int(VTIME)] = 2 // 200ms poll timeout for clean redraws
        }
        if tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) == 0 {
            rawModeEnabled = true
        }
    }

    private func disableRawMode() {
        guard rawModeEnabled else { return }
        var restore = originalTermios
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &restore)
        rawModeEnabled = false
    }

    private func terminalSize() -> (rows: Int, cols: Int) {
        var ws = winsize()
        if ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == 0, ws.ws_row > 0, ws.ws_col > 0 {
            return (Int(ws.ws_row), Int(ws.ws_col))
        }
        return (24, 80)
    }

    private func writeRaw(_ s: String) {
        s.withCString { ptr in
            var remaining = strlen(ptr)
            var offset = 0
            while remaining > 0 {
                let written = Darwin.write(STDOUT_FILENO, ptr.advanced(by: offset), remaining)
                if written <= 0 { break }
                remaining -= written
                offset += written
            }
        }
    }

    private func readByte() -> UInt8? {
        var b: UInt8 = 0
        let n = Darwin.read(STDIN_FILENO, &b, 1)
        return n == 1 ? b : nil
    }

    private func handleKey() {
        guard let b = readByte() else { return }

        if editingSearch {
            switch b {
            case 27: // Esc
                editingSearch = false
                statusMessage = "Search canceled"
            case 13, 10: // Enter
                editingSearch = false
                selectedIndex = 0
                statusMessage = searchQuery.isEmpty ? "Showing all visible atoms" : "Filtered by '\(searchQuery)'"
            case 127, 8: // Backspace
                if !searchQuery.isEmpty { searchQuery.removeLast() }
            case 3: // Ctrl-C
                shouldQuit = true
            default:
                if b >= 32 && b < 127 {
                    searchQuery.append(Character(UnicodeScalar(b)))
                }
            }
            return
        }

        switch b {
        case 3, UInt8(ascii: "q"), UInt8(ascii: "Q"):
            shouldQuit = true
        case 9: // Tab
            let next = (activeTab.rawValue + 1) % Tab.allCases.count
            activeTab = Tab(rawValue: next) ?? .search
            selectedIndex = 0
        case UInt8(ascii: "1"):
            activeTab = .search; selectedIndex = 0
        case UInt8(ascii: "2"):
            activeTab = .airlock; selectedIndex = 0
        case UInt8(ascii: "3"):
            activeTab = .status; selectedIndex = 0
        case UInt8(ascii: "/"):
            activeTab = .search
            editingSearch = true
            statusMessage = "Type query · Enter apply · Esc cancel"
        case UInt8(ascii: "l"), UInt8(ascii: "L"):
            let curIdx = Self.lenses.firstIndex(of: store.activeLens) ?? 0
            let nextLens = Self.lenses[(curIdx + 1) % Self.lenses.count]
            store.activeLens = nextLens
            selectedIndex = 0
            statusMessage = "Lens -> \(nextLens.displayName)"
        case UInt8(ascii: "r"), UInt8(ascii: "R"):
            store.reloadFromStore()
            statusMessage = "Reloaded SQLite store"
        case UInt8(ascii: "j"):
            selectedIndex += 1
        case UInt8(ascii: "k"):
            selectedIndex = max(0, selectedIndex - 1)
        case UInt8(ascii: "a"), UInt8(ascii: "A"):
            if activeTab == .airlock {
                let pending = store.airlockQueue
                if selectedIndex < pending.count {
                    let env = pending[selectedIndex]
                    if store.approveAirlock(atomHash: env.atomHash) {
                        statusMessage = "Approved \(env.atomHash.prefix(12))"
                    }
                }
            }
        case UInt8(ascii: "d"), UInt8(ascii: "D"):
            if activeTab == .airlock {
                let pending = store.airlockQueue
                if selectedIndex < pending.count {
                    let env = pending[selectedIndex]
                    store.rejectAirlock(atomHash: env.atomHash)
                    selectedIndex = max(0, selectedIndex - 1)
                    statusMessage = "Dropped \(env.atomHash.prefix(12))"
                }
            }
        case 27: // Escape sequence (arrows)
            if let b2 = readByte(), b2 == UInt8(ascii: "["), let b3 = readByte() {
                if b3 == UInt8(ascii: "B") { selectedIndex += 1 }
                else if b3 == UInt8(ascii: "A") { selectedIndex = max(0, selectedIndex - 1) }
            }
        default:
            break
        }
    }

    private func render() {
        let size = terminalSize()
        let cols = max(40, size.cols)
        let rows = max(12, size.rows)
        let st = store.statusSnapshot()

        var out = "\u{1b}[H\u{1b}[2J"
        // Header bar
        let header = " FERROMEMORIES v\(st.version)  |  Lens: \(store.activeLens.displayName)  |  Atoms: \(st.atomsCount)  |  Airlock: \(st.airlockPendingCount) "
        out += "\u{1b}[48;5;236m\u{1b}[97m\u{1b}[1m" + fit(header, width: cols) + "\u{1b}[0m\r\n"

        // Tabs bar
        var tabsLine = " "
        for tab in Tab.allCases {
            if tab == activeTab {
                tabsLine += "\u{1b}[41m\u{1b}[97m \(tab.title) \u{1b}[0m "
            } else {
                tabsLine += "\u{1b}[90m[\(tab.title)]\u{1b}[0m "
            }
        }
        out += tabsLine + "\r\n"
        out += "\u{1b}[90m" + String(repeating: "─", count: cols) + "\u{1b}[0m\r\n"

        let bodyRows = max(4, rows - 5)

        switch activeTab {
        case .search:
            let promptPrefix = editingSearch ? "\u{1b}[91m/ \u{1b}[0m" : "\u{1b}[90m/ \u{1b}[0m"
            let qDisplay = searchQuery.isEmpty ? (editingSearch ? "_" : "(press / to search)") : (editingSearch ? "\(searchQuery)_" : searchQuery)
            out += " " + promptPrefix + qDisplay + "\r\n"

            let hits: [SearchHit]
            if searchQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                let visible = store.atoms.filter {
                    MemoryRouter.isAtomVisible($0, lens: store.activeLens, activeVault: store.activeLens == .isolated ? "isolated-client" : "helms-ai", activeRepo: "")
                }
                hits = visible.map { atom in
                    SearchHit(
                        atom: atom,
                        scores: ScoreBreakdown(bm25: 0, vector: 0, graph: 0, freshness: 1, trust: 1, rrfScore: atom.synapticWeight),
                        cardTokens: 0
                    )
                }
            } else {
                hits = store.search(query: searchQuery, lens: store.activeLens, budgetTokens: 1200).hits
            }

            if selectedIndex >= hits.count { selectedIndex = max(0, hits.count - 1) }

            if hits.isEmpty {
                out += "\r\n  \u{1b}[90mNo matching atoms. Add one via `ferro-memories remember` or run `ferro-memories sync`.\u{1b}[0m\r\n"
            } else {
                for idx in 0..<min(hits.count, bodyRows - 2) {
                    let h = hits[idx]
                    let marker = idx == selectedIndex ? "\u{1b}[48;5;238m\u{1b}[97m▸ " : "  "
                    let reset = idx == selectedIndex ? "\u{1b}[0m" : ""
                    let line = "[\(h.atom.kind.rawValue)] \(h.atom.title)  ·  \(h.freshnessText)  ·  vault:\(h.atom.vaultId)"
                    out += marker + fit(line, width: cols - 3) + reset + "\r\n"
                }
            }

        case .airlock:
            let queue = store.airlockQueue
            if selectedIndex >= queue.count { selectedIndex = max(0, queue.count - 1) }
            out += " \u{1b}[90mKeys: a approve · d drop · j/k move\u{1b}[0m\r\n"
            if queue.isEmpty {
                out += "\r\n  \u{1b}[90mOutbound Airlock is empty. Stage Ring 1-3 atoms with `ferro-memories synapse stage <id>`.\u{1b}[0m\r\n"
            } else {
                for idx in 0..<min(queue.count, bodyRows - 2) {
                    let env = queue[idx]
                    let state = env.approved ? "[APPROVED]" : "[PENDING]"
                    let marker = idx == selectedIndex ? "\u{1b}[48;5;238m\u{1b}[97m▸ " : "  "
                    let reset = idx == selectedIndex ? "\u{1b}[0m" : ""
                    let line = "\(state) R\(env.ring) \(env.title)  (\(env.atomHash.prefix(12)))"
                    out += marker + fit(line, width: cols - 3) + reset + "\r\n"
                }
            }

        case .status:
            let lines = [
                "Version:        \(st.version)",
                "Contract:       \(st.contractId)",
                "Database:       \(store.databaseURL?.path ?? ":memory:")",
                "Atoms:          \(st.atomsCount) (fresh: \(st.freshCount), aged: \(st.agedCount), drifted: \(st.driftedCount), orphaned: \(st.orphanedCount))",
                "Episodes:       \(st.episodesCount)",
                "Redactions:     \(st.redactionsApplied)",
                "Dead Letters:   \(st.deadLettersCount)",
                "Airlock Queue:  \(st.airlockPendingCount) pending",
                "Trusted Peers:  \(store.peers().count)",
                "Active Lens:    \(st.activeLens)",
                "Embedder:       \(st.activeEmbedder)",
                "Harnesses:      \(SmartAutoDetect.detectHarnesses().map(\.id).joined(separator: ", "))",
            ]
            for line in lines.prefix(bodyRows) {
                out += "  " + fit(line, width: cols - 3) + "\r\n"
            }
        }

        // Bottom status bar
        out += "\u{1b}[\(rows);1H\u{1b}[48;5;235m\u{1b}[37m" + fit(" \(statusMessage)", width: cols) + "\u{1b}[0m"
        writeRaw(out)
    }

    private func fit(_ s: String, width: Int) -> String {
        guard width > 0 else { return "" }
        if s.count >= width {
            return String(s.prefix(max(0, width)))
        }
        return s + String(repeating: " ", count: width - s.count)
    }
}
