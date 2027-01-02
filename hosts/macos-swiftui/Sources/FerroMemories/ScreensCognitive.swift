import FerroMemoriesKit
import SwiftUI

// MARK: - Home forms

struct RememberAtomPanel: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        FerroCard(highlighted: true) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add a memory").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                    Text("Secrets are removed before it is saved. Memories that cite a .env file are refused.").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                }
                Spacer()
                FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Title").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Short title…", text: $model.rememberTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kind").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.rememberKind, options: AtomKind.allCases, label: { $0.displayName }, minWidth: 130, height: 30)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("May be shared with").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.rememberRing, options: TrustRing.allCases, label: { $0.audience }, minWidth: 100, height: 30)
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What to remember").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Actionable fix or decision…", text: $model.rememberSummary)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("File it is about").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Relative path…", text: $model.rememberPath)
                        .textFieldStyle(.plain)
                        .font(theme.monoFont(11.5))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .frame(width: 200)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Error code").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Optional code…", text: $model.rememberErrorSig)
                        .textFieldStyle(.plain)
                        .font(theme.monoFont(11.5))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .frame(width: 120)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(" ").font(.system(size: 11))
                    FerroSecondaryButton("Save memory", highlighted: true, height: 30) { model.submitRememberAtom() }
                }
            }
        }
    }
}

struct EditAtomPanel: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let atomId: String

    var body: some View {
        FerroCard(highlighted: true) {
            HStack {
                Text("Edit this memory").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Title").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Short title…", text: $model.editTitle)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kind").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.editKind, options: AtomKind.allCases, label: { $0.displayName }, minWidth: 130, height: 30)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("May be shared with").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.editRing, options: TrustRing.allCases, label: { $0.audience }, minWidth: 100, height: 30)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("What to remember").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                TextField("What to remember…", text: $model.editSummary)
                    .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                    .padding(7).background(theme.canvas)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Files it is about").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Comma-separated relative paths…", text: $model.editCitedPathsText)
                        .textFieldStyle(.plain).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Vault").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Vault ID…", text: $model.editVault)
                        .textFieldStyle(.plain).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                        .padding(7).frame(width: 160).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(" ").font(.system(size: 11))
                    FerroSecondaryButton("Save changes", highlighted: true, height: 30) { model.submitEditAtom() }
                }
            }
        }
    }
}

struct SupersedeAtomPanel: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let oldAtomId: String

    var body: some View {
        FerroCard(highlighted: true) {
            HStack {
                Text("Replace this memory").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            }
            Text("Agents get the new memory first. The old one stays in the list, marked as replaced.")
                .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("New title").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Short title…", text: $model.supersedeTitle)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("What to remember").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("What is true now…", text: $model.supersedeSummary)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kind").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.supersedeKind, options: AtomKind.allCases, label: { $0.displayName }, minWidth: 125, height: 30)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(" ").font(.system(size: 11))
                    FerroSecondaryButton("Replace", highlighted: true, height: 30) { model.submitSupersedeAtom() }
                }
            }
        }
    }
}

struct ForgetConfirmBanner: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let atomId: String

    var body: some View {
        HStack {
            Text("Forget “\(model.atoms.first { $0.id == atomId }?.title ?? atomId)”? This deletes it from this Mac.")
                .font(theme.bodyFont(13, weight: .medium)).foregroundStyle(theme.textPrimary)
            Spacer()
            FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            FerroSecondaryButton("Forget it", highlighted: true, height: 26) { model.confirmForgetAtom() }
        }
        .padding(10)
        .background(theme.danger.opacity(0.12))
        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.danger, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
    }
}

// MARK: - 2. Interactive 3D Knowledge Graph Explorer

struct KnowledgeGraphView: View {
    let model: FerroMemoriesAppModel

    var body: some View {
        KnowledgeGraph3DView(model: model)
    }
}
