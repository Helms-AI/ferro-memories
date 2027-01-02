import FerroMemoriesKit
import SwiftUI

// MARK: - Sharing: what is about to leave this Mac

struct SharingScreen: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let review = SharingReview(queue: model.airlockQueue, atoms: model.atoms, sent: model.sentCopies, selectedID: model.selectedAirlockHash)
        VStack(spacing: 0) {
            SharingBand(model: model, review: review)
            if model.showConnections {
                ConnectionsPanel(model: model)
            } else if let selected = review.selected {
                HStack(spacing: 0) {
                    CopyList(model: model, review: review)
                    Rectangle().fill(theme.borderSubtle).frame(width: 1)
                    CopyDetail(model: model, copy: selected).id(selected.id).frame(width: 480)
                }
            } else {
                NothingToReview(model: model)
            }
        }
    }
}

private struct SharingBand: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let review: SharingReview

    private var blocked: String? {
        if review.approved.isEmpty { return "Approve a memory to send it" }
        if model.sharingRoutes.isEmpty { return "Turn on a route under Connections" }
        return nil
    }

    var body: some View {
        HStack(spacing: theme.spaceXl) {
            CharacterPicture(pose: .holdingTheDoor).frame(width: 280).frame(minHeight: 168, maxHeight: .infinity).clipped()
            VStack(alignment: .leading, spacing: theme.spaceSm) {
                Text(review.headline)
                    .heading(.screen)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Nothing leaves this Mac until you approve it and choose Send.")
                    .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(model.sharingOutcomes, id: \.route) { outcome in
                    Label(outcome.text, systemImage: outcome.succeeded ? "checkmark" : "exclamationmark.triangle")
                        .font(theme.bodyFont(.body, weight: .medium))
                        .foregroundStyle(outcome.succeeded ? theme.textPrimary : theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, theme.spaceLg)
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: theme.spaceSm) {
                if !review.waiting.isEmpty || !review.approved.isEmpty {
                    FerroPrimaryButton(
                        title: model.isSyncingSynapse ? "Sending…" : review.approved.isEmpty ? "Send" : "Send \(review.approved.count) approved",
                        height: 32, disabled: blocked != nil || model.isSyncingSynapse
                    ) { model.sendApproved() }
                    if let blocked {
                        Text(blocked).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textSecondary)
                    }
                }
                FerroSecondaryButton(model.showConnections ? "Back to the review" : "Connections") {
                    withAnimation(theme.medMotion) { model.showConnections.toggle() }
                }
            }
            .fixedSize()
        }
        .padding(.trailing, 20)
        .fixedSize(horizontal: false, vertical: true)
        .background(theme.surface)
        .overlay(alignment: .bottom) { HairLine() }
    }
}

// MARK: - The list

private struct CopyList: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let review: SharingReview

    private enum Entry: Identifiable {
        case heading(String, Int)
        case copy(SharingReview.Copy)
        var id: String {
            switch self {
            case let .heading(title, _): title
            case let .copy(copy): copy.id
            }
        }
    }

    /// One sequence, so a row that moves from waiting to approved is drawn anew.
    private var entries: [Entry] {
        [("Waiting for your review", review.waiting), ("Approved, not sent yet", review.approved), ("Sent", review.sent)]
            .filter { !$0.1.isEmpty }
            .flatMap { title, copies in [.heading(title, copies.count)] + copies.map(Entry.copy) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(entries) { entry in
                    switch entry {
                    case let .heading(title, count):
                        HStack(spacing: 6) {
                            Text(title).font(theme.bodyFont(.detail, weight: .semibold))
                            Text("\(count)").font(theme.bodyFont(.detail, weight: .regular))
                        }
                        .foregroundStyle(theme.textSecondary)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 14)
                        .padding(.bottom, 6)
                    case let .copy(copy):
                        CopyRow(copy: copy, selected: copy.id == review.selected?.id) { model.selectedAirlockHash = copy.id }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct CopyRow: View {
    @Environment(\.uiTheme) private var base
    let copy: SharingReview.Copy
    let selected: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        let theme = base.over(selected ? .chosen : hovering ? .hover : nil)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: theme.spaceSm) {
                    Text(copy.title).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary).lineLimit(1)
                    Spacer(minLength: theme.spaceSm)
                    Text(copy.audience).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize()
                }
                Text(copy.cautions.first?.text ?? copy.summary)
                    .font(theme.bodyFont(.detail, weight: .regular))
                    .foregroundStyle(copy.cautions.isEmpty ? theme.textSecondary : theme.warning)
                    .lineLimit(1)
            }
            .padding(.horizontal, theme.spaceMd)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .chosenRow(selected, hovering: hovering)
            .overlay(alignment: .top) { HairLine(betweenRows: true) }
            .contentShape(Rectangle())
        }
        .pressable(.row)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - The chosen copy

private struct CopyDetail: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let copy: SharingReview.Copy
    @State private var showsRecord = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !copy.cautions.isEmpty { cautions }
                    letter
                    if !copy.keptHere.isEmpty { section("Stays on this Mac", copy.keptHere.joined(separator: ". ") + ".") }
                    record
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            actions
        }
        .frame(maxHeight: .infinity)
        .background(theme.surface)
    }

    private var cautions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Look closely").font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.warning)
                .accessibilityAddTraits(.isHeader)
            ForEach(copy.cautions, id: \.text) { caution in
                Text(caution.excerpts.isEmpty ? caution.text : "\(caution.text): \(caution.excerpts.joined(separator: ", "))")
                    .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Exactly the words that are sent, set apart from everything the app says about them.
    private var letter: some View {
        VStack(alignment: .leading, spacing: theme.spaceSm) {
            Text(copy.audience == TrustRing.ring3Ecosystem.audience ? "Everyone can read this" : "\(copy.audience) \(copy.sent ? "can" : "will") read this")
                .font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textSecondary)
            VStack(alignment: .leading, spacing: 10) {
                Text(marked(copy.title)).heading(.card).accessibilityAddTraits(.isHeader)
                Text(marked(copy.summary)).font(theme.bodyFont(.lead, weight: .regular)).foregroundStyle(theme.textPrimary).lineSpacing(theme.lineSpacing(.lead))
                if !copy.file.isEmpty { Text(marked(copy.file)).font(theme.monoFont(.path)).foregroundStyle(theme.info) }
                Text(copy.kind).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .padding(theme.spaceLg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.canvas)
            .overlay(RoundedRectangle(cornerRadius: theme.cardRadius).strokeBorder(theme.borderStrong, lineWidth: theme.borderWidth))
            .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius))
        }
    }

    /// Underlines the words that a caution names.
    private func marked(_ text: String) -> AttributedString {
        var styled = AttributedString(text)
        for excerpt in copy.cautions.flatMap(\.excerpts) {
            var start = styled.startIndex
            while let range = styled[start...].range(of: excerpt) {
                styled[range].foregroundColor = theme.warning
                styled[range].underlineStyle = .single
                start = range.upperBound
            }
        }
        return styled
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: theme.spaceXs) {
            Text(title).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textSecondary)
            Text(text).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textPrimary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var record: some View {
        VStack(alignment: .leading, spacing: theme.spaceSm) {
            FerroSecondaryButton(showsRecord ? "Hide the signed record" : "Show the signed record") {
                withAnimation(theme.medMotion) { showsRecord.toggle() }
            }
            if showsRecord {
                Text(theme.colored(record: copy.record)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .outputBlock()
            }
        }
    }

    private var actions: some View {
        HStack(spacing: theme.spaceSm) {
            if copy.sent {
                Text("Already sent. It can't be taken back from here.")
                    .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
            } else if copy.approved {
                FerroSecondaryButton("Take back approval", height: 32) { model.withdrawApproval(copy) }
            } else {
                FerroSecondaryButton("Approve", highlighted: true, height: 32) { model.approve(copy) }.disabled(!copy.canApprove)
                FerroSecondaryButton(copy.canApprove ? "Keep on this Mac" : "Remove", height: 32) { model.keepHere(copy) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .frame(height: 56)
        .overlay(alignment: .top) { HairLine() }
    }
}

private struct NothingToReview: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spaceMd) {
            Text("New memories for your team appear here after each sleep.")
                .font(theme.bodyFont(.lead, weight: .regular)).foregroundStyle(theme.textPrimary)
            Text("Sleep is when FerroMemories sorts what your agents learned. It runs by itself, or you can start it now.")
                .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
            FerroSecondaryButton("Look for memories to share", height: 32) { model.triggerRemSleep() }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 520, alignment: .leading)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Connections: people and routes

private struct ConnectionsPanel: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 40) {
                people.frame(maxWidth: .infinity, alignment: .leading)
                routes.frame(width: 400, alignment: .leading)
            }
            .padding(theme.spaceXl)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).heading(.section).accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
    }

    private var people: some View {
        VStack(alignment: .leading, spacing: theme.spaceMd) {
            heading("Paired Macs")
            if model.storedPeers.isEmpty { note("None yet. Create an invite for another Mac, or paste one you received.") }
            ForEach(model.storedPeers) { peer in
                HStack(spacing: theme.spaceMd) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(peer.displayName).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary)
                        Text(peer.verified ? "Key \(peer.fingerprint.prefix(16))" : "Key not verified")
                            .font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(peer.verified ? theme.textSecondary : theme.warning)
                    }
                    Spacer(minLength: theme.spaceSm)
                    FerroSecondaryButton("Remove") { model.removePeer(id: peer.id) }
                }
                .padding(.vertical, theme.spaceSm)
                .overlay(alignment: .top) { HairLine(betweenRows: true) }
            }
            HStack(spacing: theme.spaceSm) {
                FerroSecondaryButton("Create an invite") { model.generatePairingInvite() }
                FerroSecondaryButton("Use an invite") {
                    withAnimation(theme.medMotion) { model.showAcceptInviteSheet.toggle() }
                }
            }
            if model.showAcceptInviteSheet { useInvite }
            if !model.pairingInviteToken.isEmpty { invite }
            if !model.pairingStatusMessage.isEmpty { note(model.pairingStatusMessage) }
        }
    }

    private var useInvite: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Invite from the other Mac").font(theme.bodyFont(.body, weight: .medium)).foregroundStyle(theme.textPrimary)
            HStack(spacing: theme.spaceSm) {
                TextField("ferro-synapse://pair?…", text: $model.acceptInviteInput)
                    .textFieldStyle(.plain).font(theme.monoFont(.path)).foregroundStyle(theme.textPrimary)
                    .padding(theme.spaceSm)
                    .inputFrame()
                    .accessibilityLabel("Invite from the other Mac")
                FerroSecondaryButton("Pair", height: 32) { model.acceptPeerInvite() }
            }
        }
    }

    private var invite: some View {
        HStack(alignment: .top, spacing: theme.spaceLg) {
            if let code = model.pairingQrImage {
                Image(nsImage: code).interpolation(.none).resizable().frame(width: 132, height: 132).padding(6).background(Color.white)
                    .accessibilityLabel("Invite as a QR code")
            }
            VStack(alignment: .leading, spacing: theme.spaceSm) {
                note("This invite works for 15 minutes. Send it only to someone you trust.")
                HStack(spacing: theme.spaceSm) {
                    FerroSecondaryButton("Copy invite") { model.copyPairingToken() }
                    FerroSecondaryButton("Close") {
                        model.pairingInviteToken = ""
                        model.pairingQrImage = nil
                        model.pairingStatusMessage = ""
                    }
                }
            }
        }
    }

    private var routes: some View {
        VStack(alignment: .leading, spacing: theme.spaceMd) {
            heading("Send through")
            ForEach(SynapseTransportKind.sendRoutes) { route in
                let on = model.enabledTransports.contains(route)
                HStack(alignment: .top, spacing: theme.spaceMd) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(route.routeName).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary)
                        note(route.routeNote)
                    }
                    Spacer(minLength: theme.spaceSm)
                    FerroToggleSwitch(isOn: on) {
                        if on { model.enabledTransports.remove(route) } else { model.enabledTransports.insert(route) }
                    }
                    .accessibilityLabel(route.routeName)
                }
                .padding(.vertical, 10)
                .overlay(alignment: .top) { HairLine(betweenRows: true) }
            }
        }
    }
}
