import FerroMemoriesKit
import SwiftUI

// MARK: - Assistant: ask your memories a question, and see what came in

struct AssistantScreen: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        HStack(spacing: 0) {
            Conversation(model: model)
            Rectangle().fill(theme.borderSubtle).frame(width: 1)
            RecentList(model: model).frame(width: 400).background(theme.rail)
        }
    }
}

private struct Conversation: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    private static let questions = ["What did you learn?", "Any noise to clean?", "How are you tuning?"]

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.consoleMessages) { MessageRow(message: $0, model: model).id($0.id) }
                    }
                    .padding(.horizontal, 20)
                }
                .onChange(of: model.consoleAutoScrollTick) { _, _ in
                    if let last = model.consoleMessages.last?.id { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
            composer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: theme.spaceSm) {
                ForEach(Self.questions, id: \.self) { question in
                    FerroSecondaryButton(question) { model.sendConsoleMessage(question) }
                }
                Spacer(minLength: 0)
                FerroSecondaryButton("Start over") { model.clearConsoleMessages() }
            }
            HStack(spacing: 8) {
                TextField("", text: $model.consoleInput)
                    .textFieldStyle(.plain)
                    .overlay(alignment: .leading) {
                        // macOS draws its own prompt too dim to read.
                        if model.consoleInput.isEmpty {
                            Text("Ask about your memories…").foregroundStyle(theme.textMuted).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .font(theme.bodyFont(.lead, weight: .regular)).foregroundStyle(theme.textPrimary)
                    .accessibilityLabel("Question")
                    .padding(.horizontal, theme.spaceMd)
                    .frame(height: 36)
                    .inputFrame(.prompt)
                    .onSubmit { model.sendConsoleMessage() }
                FerroPrimaryButton(title: model.isConsoleStreaming ? "Answering…" : "Ask", height: 36, disabled: !canAsk) { model.sendConsoleMessage() }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(theme.surface)
        .overlay(alignment: .top) { HairLine() }
    }

    private var canAsk: Bool { !model.consoleInput.allSatisfy(\.isWhitespace) }
}

private struct MessageRow: View {
    @Environment(\.uiTheme) private var theme
    let message: IntelligenceConsoleMessage
    let model: FerroMemoriesAppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Spacer(minLength: theme.spaceSm)
                Text(message.timestamp, style: .time).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textSecondary)
            }
            Text(message.body.isEmpty && message.isStreaming ? "Looking through your memories…" : message.body)
                .font(theme.bodyFont(.reading, weight: .regular)).foregroundStyle(theme.textPrimary).lineSpacing(theme.lineSpacing(.reading))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            ForEach(message.citations) { cited in
                Button { model.selectCitedMemory(cited.atomId) } label: {
                    HStack(spacing: theme.spaceSm) {
                        Text(cited.title).foregroundStyle(theme.link).lineLimit(1)
                        Spacer(minLength: theme.spaceSm)
                        Text(cited.kind.displayName).foregroundStyle(theme.textSecondary).fixedSize()
                    }
                    .font(theme.bodyFont(.body, weight: .regular))
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .pressable()
                .help("Open this memory")
            }
            if let action = message.suggestedAction, let label = Self.actions[action] {
                FerroSecondaryButton(label) { model.executeConsoleSuggestedAction(action) }.padding(.top, 2)
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { HairLine(betweenRows: true) }
    }

    private static let actions = ["quarantine_noise": "Set aside noise", "merge_duplicates": "Merge near copies", "run_tune": "Adapt the ranking now", "optimize_db": "Optimise the database"]

    private var name: String {
        if message.role == .user { return "You" }
        return message.headline.isEmpty ? "Assistant" : message.headline
    }
}

private struct RecentList: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let recent = model.filteredHippocampusResult
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: theme.spaceSm) {
                Text("What came in").heading(.section).accessibilityAddTraits(.isHeader)
                Spacer(minLength: theme.spaceSm)
                FerroDropdown(selection: $model.hippocampusFilter, options: HippocampusFilterMode.allCases, label: Self.name, minWidth: 150, height: 28)
            }
            .padding(.vertical, 14)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(recent.items) { item in
                        Button { if let id = item.atomId { model.selectCitedMemory(id) } } label: { row(item) }
                            .pressable()
                            .disabled(item.atomId == nil)
                    }
                    if recent.items.isEmpty || recent.hiddenNoiseCount > 0 {
                        Text(recent.hiddenNoiseCount > 0 ? "\(SleepPresentation.count(recent.hiddenNoiseCount, "entry", "entries")) hidden as noise." : "Nothing here yet.")
                            .font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
                            .padding(.vertical, theme.spaceMd)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func row(_ item: HippocampusDisplayItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: theme.spaceSm) {
                Text(item.headline).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary).lineLimit(1)
                Spacer(minLength: theme.spaceSm)
                Text(item.timestamp, style: .time).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize()
            }
            Text(item.detail).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary).lineLimit(2)
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { HairLine(betweenRows: true) }
        .contentShape(Rectangle())
    }

    private static func name(_ filter: HippocampusFilterMode) -> String {
        switch filter {
        case .importantOnly: "Important"
        case .promotedOnly: "Saved as memory"
        case .allEvents: "Everything"
        case .noiseFolded: "Hidden as noise"
        }
    }
}
