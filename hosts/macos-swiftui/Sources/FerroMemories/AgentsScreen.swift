import FerroMemoriesKit
import SwiftUI

// MARK: - Agents: who uses your memory?

struct AgentsScreen: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        let shown = model.agentsPresentation
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: theme.spaceLg) {
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text(shown.headline).heading(.screen).accessibilityAddTraits(.isHeader)
                    Text("Connected agents read and save the same memories.").font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
                Spacer(minLength: theme.spaceSm)
                FerroSecondaryButton("Look again") { model.refreshAgents() }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, theme.spaceLg)
            .background(theme.surface)
            .overlay(alignment: .bottom) { HairLine() }
            HStack(spacing: 0) {
                AgentList(agents: shown.agents, selectedID: shown.selected?.id) { model.selectedHarnessId = $0 }
                Rectangle().fill(theme.borderSubtle).frame(width: 1)
                ScrollView {
                    VStack(alignment: .leading, spacing: 30) {
                        if let agent = shown.selected {
                            AgentDetails(agent: agent, message: model.agentMessage, connect: model.connectSelectedAgent, disconnect: model.disconnectSelectedAgent)
                        }
                        SearchNote(text: shown.searchNote)
                        if !model.savedKeys.isEmpty { UnusedKeys(keys: model.savedKeys, remove: model.removeSavedKey) }
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: 440)
                .frame(maxHeight: .infinity)
                .background(theme.rail)
            }
        }
        .onAppear { model.refreshAgents() }
    }
}

private struct AgentList: View {
    @Environment(\.uiTheme) private var theme
    let agents: [AgentsPresentation.Agent]
    let selectedID: String?
    let select: (String) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if agents.isEmpty {
                    Text("Install a coding agent such as Claude Code or Codex, start it once, then look again.")
                        .font(theme.bodyFont(.lead, weight: .regular)).foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true).padding(20)
                }
                ForEach(agents) { agent in
                    Button { select(agent.id) } label: { row(agent) }
                        .pressable(.row)
                        .accessibilityAddTraits(agent.id == selectedID ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ agent: AgentsPresentation.Agent) -> some View {
        let theme = self.theme.over(agent.id == selectedID ? .chosen : nil)
        return HStack(alignment: .firstTextBaseline, spacing: theme.spaceLg) {
            VStack(alignment: .leading, spacing: theme.spaceXs) {
                Text(agent.name).font(theme.bodyFont(.lead, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Text(agent.detail).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: theme.spaceSm)
            Text(agent.state.label)
                .font(theme.bodyFont(.detail, weight: agent.state == .incomplete ? .semibold : .regular))
                .foregroundStyle(agent.state == .incomplete ? theme.warning : agent.state == .connected ? theme.textPrimary : theme.textSecondary)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .chosenRow(agent.id == selectedID)
        .overlay(alignment: .bottom) { HairLine(betweenRows: true) }
        .contentShape(Rectangle())
    }
}

private struct AgentDetails: View {
    @Environment(\.uiTheme) private var theme
    let agent: AgentsPresentation.Agent
    let message: String
    let connect: () -> Void
    let disconnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(agent.name).heading(.title).accessibilityAddTraits(.isHeader)
            Text(agent.state == .notConnected ? "Connecting changes these files:" : "FerroMemories uses these files:")
                .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
            VStack(alignment: .leading, spacing: theme.spaceMd) {
                ForEach(agent.files, id: \.path) { file in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.purpose).font(theme.bodyFont(.body, weight: .medium)).foregroundStyle(theme.textPrimary)
                        Text(file.path).font(theme.monoFont(.path)).foregroundStyle(theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Text("Your other settings stay. Before a settings file changes, a copy is saved beside it.")
                .font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            if let hint = agent.hint {
                Text(hint).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: theme.spaceSm) {
                if let action = agent.action { FerroPrimaryButton(title: action, height: 32, action: connect) }
                if agent.state != .notConnected { FerroSecondaryButton("Disconnect", height: 32, action: disconnect) }
            }
            if !message.isEmpty {
                Text(message).font(theme.bodyFont(.body, weight: .medium)).foregroundStyle(theme.textPrimary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SearchNote: View {
    @Environment(\.uiTheme) private var theme
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spaceXs) {
            Text("How search works here").font(theme.bodyFont(.lead, weight: .semibold)).foregroundStyle(theme.textPrimary).accessibilityAddTraits(.isHeader)
            Text(text).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Earlier versions asked for keys that no search ever used.
private struct UnusedKeys: View {
    @Environment(\.uiTheme) private var theme
    let keys: [ByoApiVendor]
    let remove: (ByoApiVendor) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spaceSm) {
            Text("Saved API keys").font(theme.bodyFont(.lead, weight: .semibold)).foregroundStyle(theme.textPrimary).accessibilityAddTraits(.isHeader)
            Text("FerroMemories doesn't use them. They stay in your Keychain until you remove them.")
                .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            ForEach(keys) { key in
                HStack {
                    Text(key.displayName).font(theme.bodyFont(.body, weight: .medium)).foregroundStyle(theme.textPrimary)
                    Spacer(minLength: theme.spaceSm)
                    FerroSecondaryButton("Remove key") { remove(key) }.accessibilityLabel("Remove the \(key.displayName) key")
                }
            }
        }
    }
}
