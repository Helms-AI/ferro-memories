import FerroMemoriesKit
import SwiftUI

// MARK: - Search: what an agent gets for a question

struct SearchScreen: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let shown = SearchPresentation(
            question: model.searchQuery, given: model.searchResponse.hits, budget: Int(model.budgetTokensDouble),
            matches: model.searchMatches, elsewhere: model.searchElsewhere, selectedID: model.selectedHitId,
            isLooking: model.isLookingForMeaning
        )
        VStack(spacing: 0) {
            QuestionBand(model: model, shown: shown)
            if let selected = shown.selected {
                HStack(spacing: 0) {
                    ResultList(model: model, shown: shown)
                    Rectangle().fill(theme.borderSubtle).frame(width: 1)
                    ResultDetail(model: model, question: shown.question, result: selected).id(selected.id).frame(width: 480)
                }
            } else {
                NothingFound(model: model, shown: shown)
            }
        }
        .onAppear { model.runSearch() }
        .onChange(of: model.atoms) { model.runSearch() }
    }
}

private struct QuestionBand: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let shown: SearchPresentation
    @FocusState private var focused: Bool

    private static let budgets = [150, 300, 600, 1200]

    private var budget: Binding<Int> {
        Binding(get: { Int(model.budgetTokensDouble) }, set: { model.budgetTokensDouble = Double($0); model.runSearch() })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(theme.textSecondary).accessibilityHidden(true)
                    TextField("", text: $model.searchQuery)
                        .textFieldStyle(.plain)
                        .font(theme.bodyFont(18, weight: .regular))
                        .foregroundStyle(theme.textPrimary)
                        .focused($focused)
                        // macOS draws its own prompt too faintly to read, so this one uses the theme's colour.
                        .overlay(alignment: .leading) {
                            if model.searchQuery.isEmpty {
                                Text("Why does the tax table not update?")
                                    .font(theme.bodyFont(18, weight: .regular)).foregroundStyle(theme.textSecondary)
                                    .allowsHitTesting(false).accessibilityHidden(true)
                            }
                        }
                        .accessibilityLabel("Question")
                        .onChange(of: model.searchQuery) { model.runSearch() }
                        .onExitCommand { model.searchQuery = "" }
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(theme.canvas)
                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(focused ? theme.accent : theme.borderStrong, lineWidth: focused ? 2 : 1))
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                FerroDropdown(selection: budget, options: Self.budgets, label: { "\($0) tokens" }, prefix: "Room", height: 46)
                    .fixedSize()
            }
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(shown.headline)
                        .font(theme.displayFont(20)).foregroundStyle(theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(shown.note).font(theme.bodyFont(13, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if shown.isAsking {
                    FerroSecondaryButton("Copy as command") {
                        model.copyText(
                            SearchPresentation.command(question: shown.question, budget: budget.wrappedValue, lens: model.activeLens), done: "Command copied"
                        )
                    }
                }
            }
        }
        .padding(20)
        .background(theme.surface)
        .overlay(alignment: .bottom) { HairLine() }
        .onAppear { focused = true }
    }
}

// MARK: - The answer

private struct ResultList: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let shown: SearchPresentation

    private enum Entry: Identifiable {
        case heading(String)
        case result(SearchPresentation.Result)
        var id: String {
            switch self {
            case let .heading(title): title
            case let .result(result): result.id
            }
        }
    }

    /// One sequence, so a row that moves between the groups is drawn anew.
    private var entries: [Entry] {
        [(shown.isAsking ? "The agent gets" : "In this project", shown.given), ("No room for", shown.leftOut)]
            .filter { !$0.1.isEmpty }
            .flatMap { title, results in [.heading(title)] + results.map(Entry.result) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(entries) { entry in
                    switch entry {
                    case let .heading(title):
                        Text(title)
                            .font(theme.bodyFont(12.5, weight: .semibold)).foregroundStyle(theme.textSecondary)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, 14)
                            .padding(.bottom, 6)
                    case let .result(result):
                        ResultRow(question: shown.question, result: result, selected: result.id == shown.selected?.id) { model.selectedHitId = result.id }
                    }
                }
                if !shown.missing.isEmpty {
                    Text("Found nowhere: \(shown.missing.map { "“\($0)”" }.joined(separator: ", "))")
                        .font(theme.bodyFont(12.5, weight: .regular)).foregroundStyle(theme.textSecondary)
                        .padding(.top, 16)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ResultRow: View {
    @Environment(\.uiTheme) private var theme
    let question: String
    let result: SearchPresentation.Result
    let selected: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(theme.marked(question, in: result.atom.title)).font(theme.bodyFont(13, weight: .semibold)).foregroundStyle(theme.textPrimary).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(result.atom.kind.displayName).font(theme.bodyFont(12, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize()
                }
                Text(theme.marked(question, in: result.atom.summary))
                    .font(theme.bodyFont(12.5, weight: .regular)).foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.leading).lineLimit(2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? theme.elevated : hovering ? theme.surface : .clear)
            .overlay(alignment: .leading) { if selected { Rectangle().fill(theme.accent).frame(width: 3) } }
            .overlay(alignment: .top) { HairLine() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension UiThemeStyle {
    /// Underlines the words that answer the question.
    func marked(_ question: String, in text: String) -> AttributedString {
        var styled = AttributedString(text)
        for range in SearchPresentation.marks(question, in: text) {
            guard let marked = Range(range, in: styled) else { continue }
            styled[marked].foregroundColor = textPrimary
            styled[marked].underlineStyle = .single
        }
        return styled
    }
}

// MARK: - The chosen result

private struct ResultDetail: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let question: String
    let result: SearchPresentation.Result

    private var atom: MemoryAtom { result.atom }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    card
                    if !result.reasons.isEmpty {
                        section("Why it was found") {
                            ForEach(result.reasons, id: \.self) { Text($0) }
                        }
                    }
                    if !atom.body.isEmpty, atom.body != atom.summary {
                        section("If the agent asks for more") { Text(atom.body).lineSpacing(3) }
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                FerroSecondaryButton("Open memory", height: 32) { model.openInOverview(atom) }
                if let path = atom.citedPaths.first {
                    FerroSecondaryButton("Open file", height: 32) { model.openCitedFile(path) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .frame(height: 56)
            .overlay(alignment: .top) { HairLine() }
        }
        .frame(maxHeight: .infinity)
        .background(theme.surface)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("The agent reads this")
                Spacer(minLength: 8)
                Text("\(result.tokens) tokens").fontWeight(.regular)
            }
            .font(theme.bodyFont(13, weight: .semibold)).foregroundStyle(theme.textSecondary)
            VStack(alignment: .leading, spacing: 10) {
                Text(theme.marked(question, in: atom.title)).font(theme.displayFont(17)).foregroundStyle(theme.textPrimary).accessibilityAddTraits(.isHeader)
                Text(theme.marked(question, in: atom.summary)).font(theme.bodyFont(14, weight: .regular)).foregroundStyle(theme.textPrimary).lineSpacing(4)
                ForEach(atom.citedPaths, id: \.self) { Text($0).font(theme.monoFont(12)).foregroundStyle(theme.info) }
                if atom.freshness != .fresh {
                    Text(atom.freshnessText).font(theme.bodyFont(12.5, weight: .medium)).foregroundStyle(theme.warning)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.canvas)
            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(theme.bodyFont(13, weight: .semibold)).foregroundStyle(theme.textSecondary).accessibilityAddTraits(.isHeader)
            content().font(theme.bodyFont(13, weight: .regular)).foregroundStyle(theme.textPrimary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct NothingFound: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let shown: SearchPresentation

    var body: some View {
        HStack(spacing: 0) {
            CharacterPicture(pose: .emptyDrawer)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
            VStack(alignment: .leading, spacing: 14) {
                Text(model.atoms.isEmpty ? "You have no memories yet" : shown.isAsking ? "Should an agent know this?" : "No memories in this project yet")
                    .font(theme.displayFont(20)).foregroundStyle(theme.textPrimary).accessibilityAddTraits(.isHeader)
                Text("Save the answer as a memory, and the next agent that asks gets it.")
                    .font(theme.bodyFont(14, weight: .regular)).foregroundStyle(theme.textSecondary).lineSpacing(3)
                HStack(spacing: 8) {
                    FerroPrimaryButton(title: "Add a memory", height: 32) {
                        model.homeForm = .remember
                        model.selectPillar(.overview)
                    }
                    if shown.canWiden { FerroSecondaryButton("Look in everything", height: 32) { model.selectLens(.auto) } }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(36)
            .frame(width: 480)
            .frame(maxHeight: .infinity)
            .background(theme.surface)
        }
    }
}
