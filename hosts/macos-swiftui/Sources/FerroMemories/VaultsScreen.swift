import FerroMemoriesKit
import SwiftUI

// MARK: - Vaults: how far may a memory travel?

struct VaultsScreen: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let shown = model.vaultsPresentation
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: theme.spaceLg) {
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text(shown.headline).heading(.screen).accessibilityAddTraits(.isHeader)
                    Text("The first rule that fits decides how far a memory may travel.").font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
                Spacer(minLength: theme.spaceSm)
                FerroSecondaryButton("Add a rule") { model.ruleDraft = RuleDraft() }
                if shown.outsideRules > 0 {
                    FerroPrimaryButton(title: shown.outsideRules == 1 ? "Move it closer" : "Move them closer") { model.applyVaultRules() }
                        .help("Changes who may read them, and withdraws copies that wait under Sharing")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, theme.spaceLg)
            .background(theme.surface)
            .overlay(alignment: .bottom) { HairLine() }
            HStack(spacing: 0) {
                RuleList(model: model, shown: shown)
                Rectangle().fill(theme.borderSubtle).frame(width: 1)
                VaultsPanel(model: model, shown: shown).frame(width: 380)
            }
        }
        .onAppear { model.refreshVaults() }
        .sheet(item: $model.ruleDraft) { draft in
            RuleForm(draft: draft, save: model.saveRule, cancel: { model.ruleDraft = nil })
                .uiTheme(theme)
                .preferredColorScheme(theme.isDark ? .dark : .light)
        }
        .confirmationDialog("Delete this rule?", isPresented: Binding(get: { model.ruleToDelete != nil }, set: { if !$0 { model.ruleToDelete = nil } }), presenting: model.ruleToDelete) { rule in
            Button("Delete rule", role: .destructive) { model.deleteRouteRule(id: rule.id) }
        } message: { rule in
            Text("\(rule.condition). Memories that are already saved stay as they are. New ones follow the next rule that fits.")
        }
    }
}

// MARK: - The rules in order

private struct RuleList: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let shown: VaultsPresentation

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                fixed("Secrets", "Never saved: .env files, keys, credentials and the contents of .git", "Always on")
                fixed("The project's own file", projectFile, nil)
                ForEach(shown.rules) { rule in
                    row(rule)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var projectFile: String {
        guard let file = model.repoPolicyFile else { return "\(model.repoDisplayName) has no .ferro-memories.toml" }
        var text = "Vault \(file.policy.defaultVault), at most \(file.policy.maxRing.audience.lowercased())"
        if !file.policy.ignoreGlobs.isEmpty { text += ", \(file.policy.ignoreGlobs.count) excluded \(file.policy.ignoreGlobs.count == 1 ? "path" : "paths")" }
        return text
    }

    private func fixed(_ title: String, _ detail: String, _ state: String?) -> some View {
        HStack(alignment: .top, spacing: theme.spaceLg) {
            Color.clear.frame(width: 22, height: 1)
            VStack(alignment: .leading, spacing: theme.spaceXs) {
                Text(title).font(theme.bodyFont(.lead, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Text(detail).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: theme.spaceSm)
            if let state { Text(state).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary) }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .accessibilityElement(children: .combine)
        .overlay(alignment: .bottom) { HairLine(betweenRows: true) }
    }

    private func row(_ rule: VaultsPresentation.Rule) -> some View {
        HStack(alignment: .top, spacing: theme.spaceLg) {
            Text("\(rule.number)").font(theme.bodyFont(.lead, weight: .semibold)).foregroundStyle(theme.textSecondary).frame(width: 22, alignment: .trailing)
            VStack(alignment: .leading, spacing: theme.spaceXs) {
                Text(rule.condition).font(theme.bodyFont(.lead, weight: .semibold)).foregroundStyle(theme.textPrimary).fixedSize(horizontal: false, vertical: true)
                Text(rule.result).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textPrimary)
                if rule.isNeverUsed {
                    Text("Never used. A rule above it already fits everything.").font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.warning)
                } else {
                    Text("Vault \(rule.vault), \(rule.memories == 1 ? "1 memory" : "\(rule.memories) memories")")
                        .font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
            }
            Spacer(minLength: theme.spaceSm)
            Menu {
                Button("Edit") { model.editRule(id: rule.id) }
                Button("Move up") { model.moveRouteRuleUp(index: rule.number - 1) }.disabled(rule.number == 1)
                Button("Move down") { model.moveRouteRuleDown(index: rule.number - 1) }.disabled(rule.number == shown.rules.count)
                Divider()
                Button("Delete…", role: .destructive) { model.ruleToDelete = rule }
            } label: { MenuLabel(title: "Change") }
                .menuStyle(.button).pressable(.filled).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Change rule \(rule.number)")
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .overlay(alignment: .bottom) { HairLine(betweenRows: true) }
    }
}

// MARK: - Try a file, and the vaults

private struct VaultsPanel: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let shown: VaultsPresentation

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                TryAFile(answer: model.vaultAnswer(for:))
                VStack(alignment: .leading, spacing: 0) {
                    PanelHeading("Vaults")
                    Text("Choose a vault to see only what is in it. An isolated vault stays hidden everywhere else, also from your agents.")
                        .font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 3).padding(.bottom, theme.spaceSm)
                    ForEach(shown.vaults) { vault in
                        Button { model.showVault(vault.name) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(vault.name).font(theme.monoFont(.name)).foregroundStyle(theme.link).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 0)
                                Text(vault.memories == 1 ? "1 memory" : "\(vault.memories) memories").font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
                            }
                            .frame(minHeight: 30)
                            .contentShape(Rectangle())
                        }
                        .pressable()
                        .help("Show only \(vault.name) on the Overview")
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .background(theme.rail)
    }

}

private struct PanelHeading: View {
    @Environment(\.uiTheme) private var theme
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(theme.bodyFont(.lead, weight: .semibold)).foregroundStyle(theme.textPrimary).accessibilityAddTraits(.isHeader)
    }
}

/// Says what happens to a memory about one file, while you type its path.
struct TryAFile: View {
    @Environment(\.uiTheme) private var theme
    let answer: (String) -> VaultsPresentation.Answer
    @State private var path = ""

    var body: some View {
        let file = path.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: theme.spaceSm) {
            PanelHeading("Try a file")
            Text("File path").font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
            FormField("File path", text: $path, prompt: "clients/acme/invoice.md", mono: true)
            if !file.isEmpty {
                let answer = answer(file)
                Text(answer.text)
                    .font(theme.bodyFont(.reading, weight: .regular)).foregroundStyle(answer.isSaved ? theme.textPrimary : theme.warning)
                    .lineSpacing(theme.lineSpacing(.reading)).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, theme.spaceXs)
            }
        }
    }
}

// MARK: - The form

private struct RuleForm: View {
    @Environment(\.uiTheme) private var base
    @State var draft: RuleDraft
    let save: (RuleDraft) -> Void
    let cancel: () -> Void
    private var theme: UiThemeStyle { base.over(.overlay) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(draft.isNew ? "Add a rule" : "Edit the rule").heading(.title).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: theme.spaceMd) {
                Text("Which memories? All the fields you fill in must fit.").font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                field("Path contains", $draft.folder, "clients/")
                field("Path pattern", $draft.pattern, "**/*.sql")
                field("Organisation", $draft.organisation, "Helms-AI")
            }
            VStack(alignment: .leading, spacing: theme.spaceSm) {
                Text("How far may they travel?").font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                Picker("How far may they travel?", selection: $draft.reach) {
                    ForEach(RuleDraft.Reach.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.radioGroup).labelsHidden().tint(theme.accent)
            }
            field("Vault", $draft.vault, "personal")
            HStack(spacing: 10) {
                Text(draft.problem ?? "").font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.warning)
                Spacer(minLength: theme.spaceSm)
                FerroSecondaryButton("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                FerroPrimaryButton(title: "Save rule", disabled: draft.problem != nil) { save(draft) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(theme.spaceXl)
        .frame(width: 520)
        .background(theme.overlayBg)
    }

    private func field(_ label: String, _ text: Binding<String>, _ prompt: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spaceMd) {
            Text(label).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary).frame(width: 110, alignment: .leading)
            FormField(label, text: text, prompt: prompt, mono: true)
        }
    }
}

private struct FormField: View {
    @Environment(\.uiTheme) private var theme
    let label: String
    @Binding var text: String
    let prompt: String
    let mono: Bool

    init(_ label: String, text: Binding<String>, prompt: String, mono: Bool) {
        self.label = label
        _text = text
        self.prompt = prompt
        self.mono = mono
    }

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .foregroundStyle(theme.textPrimary)
            .overlay(alignment: .leading) {
                // macOS draws its own prompt too dim to read.
                if text.isEmpty {
                    Text(prompt).foregroundStyle(theme.textMuted).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .font(mono ? theme.monoFont(.name) : theme.bodyFont(.body, weight: .regular))
            .padding(.horizontal, 9).frame(minHeight: 30)
            .inputFrame()
            .accessibilityLabel(label)
    }
}
