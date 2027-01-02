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
                    Text("Add a memory").font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary)
                    Text("Secrets are removed before it is saved. Memories that cite a .env file are refused.").font(theme.bodyFont(.note, weight: .regular)).foregroundStyle(theme.textMuted)
                }
                Spacer()
                FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            }

            HStack(spacing: theme.spaceMd) {
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("Title").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Short title…", text: $model.rememberTitle)
                        .textFieldStyle(.plain)
                        .font(theme.bodyFont(.caption, weight: .regular))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .inputFrame()
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("Kind").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.rememberKind, options: AtomKind.allCases, label: { $0.displayName }, minWidth: 130, height: 30)
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("May be shared with").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.rememberRing, options: TrustRing.allCases, label: { $0.audience }, minWidth: 100, height: 30)
                }
            }

            HStack(spacing: theme.spaceMd) {
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("What to remember").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Actionable fix or decision…", text: $model.rememberSummary)
                        .textFieldStyle(.plain)
                        .font(theme.bodyFont(.caption, weight: .regular))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .inputFrame()
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("File it is about").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Relative path…", text: $model.rememberPath)
                        .textFieldStyle(.plain)
                        .font(theme.monoFont(.field))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .frame(width: 200)
                        .inputFrame()
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("Error code").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Optional code…", text: $model.rememberErrorSig)
                        .textFieldStyle(.plain)
                        .font(theme.monoFont(.field))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .frame(width: 120 * theme.points(CodeSize.field) / CodeSize.field.rawValue)
                        .inputFrame()
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text(" ").font(theme.labelFont(.field, weight: .regular))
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
                Text("Edit this memory").font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            }
            HStack(spacing: theme.spaceMd) {
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("Title").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Short title…", text: $model.editTitle)
                        .textFieldStyle(.plain).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textPrimary)
                        .padding(7).inputFrame()
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("Kind").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.editKind, options: AtomKind.allCases, label: { $0.displayName }, minWidth: 130, height: 30)
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("May be shared with").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.editRing, options: TrustRing.allCases, label: { $0.audience }, minWidth: 100, height: 30)
                }
            }
            VStack(alignment: .leading, spacing: theme.spaceXs) {
                Text("What to remember").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                TextField("What to remember…", text: $model.editSummary)
                    .textFieldStyle(.plain).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textPrimary)
                    .padding(7).inputFrame()
            }
            HStack(spacing: theme.spaceMd) {
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("Files it is about").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Comma-separated relative paths…", text: $model.editCitedPathsText)
                        .textFieldStyle(.plain).font(theme.monoFont(.field)).foregroundStyle(theme.textPrimary)
                        .padding(7).inputFrame()
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("Vault").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Vault ID…", text: $model.editVault)
                        .textFieldStyle(.plain).font(theme.monoFont(.field)).foregroundStyle(theme.textPrimary)
                        .padding(7).frame(width: 160).inputFrame()
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text(" ").font(theme.labelFont(.field, weight: .regular))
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
                Text("Replace this memory").font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            }
            Text("Agents get the new memory first. The old one stays in the list, marked as replaced.")
                .font(theme.bodyFont(.note, weight: .regular)).foregroundStyle(theme.textMuted)
            HStack(spacing: theme.spaceMd) {
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("New title").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Short title…", text: $model.supersedeTitle)
                        .textFieldStyle(.plain).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textPrimary)
                        .padding(7).inputFrame()
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("What to remember").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("What is true now…", text: $model.supersedeSummary)
                        .textFieldStyle(.plain).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textPrimary)
                        .padding(7).inputFrame()
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text("Kind").font(theme.labelFont(.field, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.supersedeKind, options: AtomKind.allCases, label: { $0.displayName }, minWidth: 125, height: 30)
                }
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text(" ").font(theme.labelFont(.field, weight: .regular))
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
                .font(theme.bodyFont(.body, weight: .medium)).foregroundStyle(theme.textPrimary)
            Spacer()
            FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            FerroSecondaryButton("Forget it", highlighted: true, height: 26) { model.confirmForgetAtom() }
        }
        .padding(10)
        .background(theme.dangerSoft)
        .overlay(RoundedRectangle(cornerRadius: theme.cardRadius).strokeBorder(theme.danger, lineWidth: theme.borderWidth))
        .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius))
    }
}
