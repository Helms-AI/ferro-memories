import FerroMemoriesKit
import SwiftUI

// MARK: - 5. Synapse Mesh & Outbound Airlock

struct SynapseMeshView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let selectedEnv = model.airlockQueue.first(where: { $0.atomHash == model.selectedAirlockHash }) ?? model.airlockQueue.first

        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroSubbarTabs(selection: $model.synapseTab, options: SynapseTab.allCases, label: \.rawValue)
                    FerroStatusDot(label: "Ed25519 + BLAKE3 + X25519 AEAD", color: theme.success)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("Test Ring-0 Block", height: 28) { model.testRing0EgressBlock() }
                    FerroSecondaryButton("Accept Invite", height: 28) { model.showAcceptInviteSheet = true }
                    FerroSecondaryButton("Pair QR", height: 28) { model.generatePairingInvite() }
                    FerroPrimaryButton(title: model.isSyncingSynapse ? "Syncing…" : "Sync Mesh", disabled: model.isSyncingSynapse) {
                        model.syncSynapseNow()
                    }
                }
            }

            Group {
                switch model.synapseTab {
                case .airlockTrust:
                    VStack(spacing: 14) {
                        if !model.ring0TestFeedback.isEmpty {
                            HStack {
                                FerroStatusDot(label: model.ring0TestFeedback, color: theme.danger)
                                Spacer()
                                FerroQuietButton(title: "Dismiss") { model.ring0TestFeedback = "" }
                            }
                            .padding(10)
                            .background(theme.danger.opacity(0.12))
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.danger, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }

                        if !model.synapseSyncFeedback.isEmpty {
                            HStack {
                                FerroStatusDot(label: model.synapseSyncFeedback, color: theme.info)
                                Spacer()
                                FerroQuietButton(title: "Dismiss") { model.synapseSyncFeedback = "" }
                            }
                            .padding(10)
                            .background(theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }

                        HStack(spacing: 12) {
                            ForEach(TrustRing.allCases) { ring in
                                FerroCard {
                                    HStack {
                                        Text(ring.displayName).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Spacer()
                                        if ring == .ring0Subconscious {
                                            FerroCategoryTag("Protected", tint: theme.success)
                                        } else {
                                            FerroStatusDot(label: ring == .ring2Team ? "Daily Review" : "Active", color: theme.success)
                                        }
                                    }
                                    Text(ringDescription(ring))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.textSecondary)
                                }
                            }
                        }

                        HStack(alignment: .top, spacing: 14) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("3-Gate Outbound Airlock · Daily Sleep Review").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text("Audit the redacted, path-generalized wire payload before approval")
                                            .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Spacer()
                                    let pending = model.airlockQueue.filter { !$0.approved }.count
                                    if pending > 0 {
                                        FerroQuietButton(title: "Approve All (\(pending))") { model.approveAllAirlock() }
                                    }
                                    Text("\(pending) pending").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                                }

                                if model.airlockQueue.isEmpty {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Outbound Airlock is empty")
                                            .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text("Run REM Sleep or stage Ring 1–3 atoms to review their signed Merkle-DAG envelopes before sync.")
                                            .font(.system(size: 11.5)).foregroundStyle(theme.textSecondary)
                                    }
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    Spacer(minLength: 0)
                                } else {
                                    ScrollView {
                                        LazyVStack(spacing: 7) {
                                            ForEach(model.airlockQueue) { env in
                                                let isSel = env.atomHash == selectedEnv?.atomHash
                                                Button {
                                                    model.selectedAirlockHash = env.atomHash
                                                } label: {
                                                    HStack {
                                                        VStack(alignment: .leading, spacing: 3) {
                                                            Text(env.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary).lineLimit(1)
                                                            Text("Ring \(env.ring) · \(env.generalizedPath) · \(env.atomHash.prefix(12))")
                                                                .font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted).lineLimit(1)
                                                        }
                                                        Spacer()
                                                        if env.approved {
                                                            FerroStatusDot(label: "Approved", color: theme.success)
                                                        } else {
                                                            FerroQuietButton(title: "Approve") { model.approveAirlockItem(env.atomHash) }
                                                            FerroQuietButton(title: "Drop") { model.rejectAirlockItem(env.atomHash) }
                                                        }
                                                    }
                                                    .padding(10)
                                                    .background(theme.elevated)
                                                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(isSel ? theme.accent : theme.borderSubtle, lineWidth: 1))
                                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                                    .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))

                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Wire Payload Inspector (0 Raw Vectors)")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    FerroCategoryTag("vectors_omitted: true", tint: theme.success)
                                }
                                if let sel = selectedEnv {
                                    ScrollView {
                                        Text(sel.payloadJson)
                                            .font(theme.monoFont(10.5))
                                            .foregroundStyle(theme.textSecondary)
                                            .padding(10)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(theme.canvas)
                                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                } else {
                                    Text("Select an Airlock envelope to inspect its redacted, path-generalized wire payload.")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.textMuted)
                                    Spacer(minLength: 0)
                                }
                            }
                            .padding(14)
                            .frame(width: 440)
                            .frame(maxHeight: .infinity, alignment: .topLeading)
                            .background(theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                case .peersTransports:
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Trusted Peer Roster").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                Text("\(model.storedPeers.count) paired").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                            }
                            if model.storedPeers.isEmpty {
                                Text("No paired peers yet. Click Pair QR to share your Ed25519 invite, or Accept Invite to add a teammate's node.")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(theme.textMuted)
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                Spacer(minLength: 0)
                            } else {
                                ScrollView {
                                    LazyVStack(spacing: 7) {
                                        ForEach(model.storedPeers) { peer in
                                            HStack {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(peer.displayName).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                                                    Text("\(peer.fingerprint.prefix(16)) · \(peer.transport) · Rings \(peer.trustedRings.map(String.init).joined(separator: ","))")
                                                        .font(theme.monoFont(10)).foregroundStyle(theme.textMuted)
                                                }
                                                Spacer()
                                                FerroStatusDot(label: peer.verified ? "Verified" : "Unverified", color: peer.verified ? theme.success : theme.warning)
                                                FerroQuietButton(title: "Remove") { model.removePeer(id: peer.id) }
                                            }
                                            .padding(9)
                                            .background(theme.elevated)
                                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))

                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("5 Pluggable Transports").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                FerroQuietButton(title: "Check Health") { model.refreshTransportHealth() }
                            }
                            ScrollView {
                                VStack(spacing: 8) {
                                    ForEach(SynapseTransportKind.allCases) { kind in
                                        let enabled = model.enabledTransports.contains(kind)
                                        let health = model.transportHealth[kind]
                                        HStack(spacing: 10) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 6) {
                                                    Text(kind.displayName).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                                    if let h = health {
                                                        Circle()
                                                            .fill(h.healthy ? theme.success : theme.textMuted)
                                                            .frame(width: 6, height: 6)
                                                    }
                                                }
                                                Text(health?.detail ?? kind.detail)
                                                    .font(theme.monoFont(10))
                                                    .foregroundStyle(theme.textMuted)
                                                    .lineLimit(2)
                                            }
                                            Spacer()
                                            FerroToggleSwitch(isOn: enabled) {
                                                if enabled { model.enabledTransports.remove(kind) } else { model.enabledTransports.insert(kind) }
                                            }
                                        }
                                        .padding(10)
                                        .background(theme.elevated)
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .padding(14)
                        .frame(width: 440)
                        .frame(maxHeight: .infinity, alignment: .topLeading)
                        .background(theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: Binding(
            get: { !model.pairingInviteToken.isEmpty },
            set: { if !$0 { model.pairingInviteToken = ""; model.pairingQrImage = nil } }
        )) {
            FerroCard(highlighted: true) {
                HStack(alignment: .top, spacing: 16) {
                    if let qr = model.pairingQrImage {
                        Image(nsImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 140, height: 140)
                            .padding(6)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Signed Ring 2 Peer Invite (15m TTL)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Spacer()
                            FerroQuietButton(title: "Copy Token") { model.copyPairingToken() }
                            FerroQuietButton(title: "Close") {
                                model.pairingInviteToken = ""
                                model.pairingQrImage = nil
                            }
                        }
                        Text(model.pairingStatusMessage)
                            .font(theme.monoFont(10.5))
                            .foregroundStyle(theme.success)
                        Text(model.pairingInviteToken)
                            .font(theme.monoFont(10))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(4)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.canvas)
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                    }
                }
            }
            .padding(16)
            .frame(minWidth: 640)
            .background(theme.canvas)
            .environment(\.uiTheme, theme)
            .preferredColorScheme(theme.isDark ? .dark : .light)
        }
        .sheet(isPresented: $model.showAcceptInviteSheet) {
            FerroCard(highlighted: true) {
                HStack {
                    Text("Accept Peer Invite (`ferro-synapse://pair?...`)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                    Spacer()
                    FerroQuietButton(title: "Cancel") { model.showAcceptInviteSheet = false }
                }
                HStack(spacing: 8) {
                    TextField("Paste signed ferro-synapse:// token…", text: $model.acceptInviteInput)
                        .textFieldStyle(.plain)
                        .font(theme.monoFont(11.5))
                        .foregroundStyle(theme.textPrimary)
                        .padding(8)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                    FerroSecondaryButton("Verify & Pair", highlighted: true, height: 32) {
                        model.acceptPeerInvite()
                    }
                }
                if !model.pairingStatusMessage.isEmpty {
                    Text(model.pairingStatusMessage)
                        .font(theme.monoFont(10.5))
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .padding(16)
            .frame(minWidth: 620)
            .background(theme.canvas)
            .environment(\.uiTheme, theme)
            .preferredColorScheme(theme.isDark ? .dark : .light)
        }
    }

    private func ringDescription(_ ring: TrustRing) -> String {
        switch ring {
        case .ring0Subconscious: return "Local only. Raw transcripts never leave node (E_RING_VIOLATION)."
        case .ring1Personal: return "E2EE personal cortex across your paired devices."
        case .ring2Team: return "Redacted, path-generalized atoms in trusted team circles."
        case .ring3Ecosystem: return "Maintainer-signed read-only framework gotcha packs."
        }
    }
}

// MARK: - 6. Vaults & Routing Studio + Full Layer 3 CRUD + Live TOML Readout

struct VaultsRoutingView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let trace = model.simulatorTrace
        let uniqueVaults: [String] = {
            var set = Set(["helms-ai", "personal", "isolated-client"])
            for a in model.atoms { set.insert(a.vaultId) }
            for r in model.store.router.userRules { set.insert(r.vaultId) }
            return set.sorted()
        }()

        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroSubbarTabs(selection: $model.vaultsTab, options: VaultsTab.allCases, label: \.rawValue)
                    Text("\(uniqueVaults.count) vaults · \(model.store.router.userRules.count) rules")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("Test .env Secret", height: 28) {
                        let prefix = model.repoRootURL?.path ?? "/repo"
                        model.simulatorPath = "\(prefix)/.env.production"
                        model.vaultsTab = .simulator
                        model.runSimulator()
                    }
                    FerroPrimaryButton(title: "+ New Routing Rule") {
                        model.editingRuleId = nil
                        model.newRulePath = ""
                        model.newRuleGlob = ""
                        model.showNewRuleForm = true
                    }
                }
            }

            Group {
                switch model.vaultsTab {
                case .rulesPolicy:
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            ForEach(uniqueVaults.prefix(4), id: \.self) { vid in
                                let count = model.atoms.filter { $0.vaultId == vid }.count
                                let isIso = MemoryRouter.isIsolatedVault(vid)
                                vaultCard(
                                    id: vid,
                                    subtitle: isIso ? "Zero cross-vault leakage" : (vid == "personal" ? "Personal Cortex · Ring 1" : "Team / Work Vault"),
                                    count: count,
                                    tag: isIso ? "Ring 0 · Isolated" : (vid == "personal" ? "Ring 1" : "Shared"),
                                    tint: isIso ? theme.warning : (vid == "personal" ? theme.info : theme.success),
                                    targetLens: isIso ? .isolated : (vid == "personal" ? .auto : .allWork)
                                )
                            }
                        }

                        HStack(alignment: .top, spacing: 14) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Unified 4-Layer Precedence (MemoryRouter)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Text("Security Floor -> .ferro-memories.toml -> Ordered User Rules -> Context Lenses")
                                    .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("Layer 1 · Hard Security Floor").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Spacer()
                                        FerroCategoryTag("On · Protected", tint: theme.success)
                                    }
                                    Text("Blocks .env*, *.pem, *.key, .netrc, .aws/credentials, .kube/config, and generated Rulebook projections.")
                                        .font(.system(size: 11.5)).foregroundStyle(theme.textSecondary)
                                }
                                .padding(10)
                                .background(theme.elevated)
                                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.success, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("Layer 2 · In-Repo .ferro-memories.toml").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Spacer()
                                        Text(model.repoDisplayName).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                    if let file = model.repoPolicyFile {
                                        Text("default_vault = \"\(file.policy.defaultVault)\" · max_ring = \(file.policy.maxRing.rawValue) · ignore_globs = \(file.ignoreGlobs.count) · rules = \(file.rules.count)")
                                            .font(theme.monoFont(10.5)).foregroundStyle(theme.textSecondary)
                                    } else {
                                        Text("No .ferro-memories.toml or .memoriesignore found in current workspace.")
                                            .font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                }
                                .padding(10).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))

                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Layer 3 · Ordered User Rules").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    Text("\(model.store.router.userRules.count) rules").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                }
                                ScrollView {
                                    LazyVStack(spacing: 7) {
                                        ForEach(Array(model.store.router.userRules.enumerated()), id: \.element.id) { idx, rule in
                                            VStack(alignment: .leading, spacing: 5) {
                                                HStack {
                                                    Text("Rule #\(idx + 1) · \(rule.id) -> vault:\(rule.vaultId)").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                                    Spacer()
                                                    FerroCategoryTag(rule.isolated ? "Ring 0 · Isolated" : "Ring \(rule.ring.rawValue)", tint: rule.isolated ? theme.warning : nil)
                                                }
                                                HStack {
                                                    let matcher = rule.pathGlob.isEmpty
                                                        ? (rule.pathContains.isEmpty ? "org=\(rule.gitOrg.isEmpty ? "*" : rule.gitOrg)" : rule.pathContains)
                                                        : "glob=\(rule.pathGlob)"
                                                    Text("match: \(matcher) · ttl=\(rule.retentionTtlDays)d · \(rule.airlockMode.rawValue)")
                                                        .font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted).lineLimit(1)
                                                    Spacer()
                                                    FerroQuietButton(title: "↑") { model.moveRouteRuleUp(index: idx) }
                                                    FerroQuietButton(title: "↓") { model.moveRouteRuleDown(index: idx) }
                                                    FerroQuietButton(title: "Edit") { model.beginEditRule(rule) }
                                                    FerroQuietButton(title: "Delete") { model.deleteRouteRule(id: rule.id) }
                                                }
                                            }
                                            .padding(10).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                case .simulator:
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Shared Rule Simulator (route-explain)").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Text("Dry-run against the identical MemoryRouter used by CLI & MCP")
                                    .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                let base = model.repoRootURL?.path ?? "/repo"
                                FerroQuietButton(title: ".env.production") { model.simulatorPath = "\(base)/.env.production"; model.runSimulator() }
                                FerroQuietButton(title: "clients/acme") { model.simulatorPath = "/Users/clients/acme/billing.swift"; model.runSimulator() }
                                FerroQuietButton(title: "AGENTS.md") { model.simulatorPath = "AGENTS.md"; model.runSimulator() }
                            }
                        }

                        Text("Target File Path").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                        HStack(spacing: 8) {
                            TextField("Enter path to simulate…", text: $model.simulatorPath)
                                .textFieldStyle(.plain)
                                .font(theme.monoFont(11.5))
                                .foregroundStyle(theme.textPrimary)
                                .padding(8)
                                .background(theme.canvas)
                                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                                .onSubmit { model.runSimulator() }
                            FerroSecondaryButton("Simulate", highlighted: true, height: 32) { model.runSimulator() }
                        }

                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("matched_layer: \(trace.matchedLayer)").font(theme.monoFont(12)).foregroundStyle(theme.info)
                                    Spacer()
                                    FerroStatusDot(label: trace.blocked ? trace.blockedReason : "vault:\(trace.vaultId) · Ring \(trace.ring)", color: trace.blocked ? theme.danger : theme.success)
                                }
                                ForEach(Array(trace.steps.enumerated()), id: \.offset) { _, step in
                                    Text("• \(step)").font(theme.monoFont(11.5)).foregroundStyle(theme.textSecondary)
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(trace.blocked ? theme.danger : theme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $model.showNewRuleForm) {
            FerroCard(highlighted: true) {
                HStack {
                    Text(model.editingRuleId == nil ? "Create Ordered Routing Rule (Layer 3)" : "Edit Routing Rule (\(model.editingRuleId ?? ""))")
                        .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                    Spacer()
                    FerroQuietButton(title: "Cancel") { model.showNewRuleForm = false }
                }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Path Contains").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                        TextField("e.g. clients/ or experiments/", text: $model.newRulePath)
                            .textFieldStyle(.plain).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                            .padding(7).background(theme.canvas)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Glob (optional)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                        TextField("e.g. **/*.swift", text: $model.newRuleGlob)
                            .textFieldStyle(.plain).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                            .padding(7).background(theme.canvas)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Target Vault").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                        TextField("personal", text: $model.newRuleVault)
                            .textFieldStyle(.plain).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                            .padding(7).frame(width: 130).background(theme.canvas)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Isolation").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                        FerroCheckbox(label: "Isolated (R0)", checked: model.newRuleIsolated) { model.newRuleIsolated.toggle() }
                            .frame(height: 30)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(" ").font(.system(size: 11))
                        FerroSecondaryButton(model.editingRuleId == nil ? "Add Rule" : "Save Rule", highlighted: true, height: 30) {
                            model.saveRouteRule()
                        }
                    }
                }
            }
            .padding(16)
            .frame(minWidth: 740)
            .background(theme.canvas)
            .environment(\.uiTheme, theme)
            .preferredColorScheme(theme.isDark ? .dark : .light)
        }
    }

    private func vaultCard(id: String, subtitle: String, count: Int, tag: String, tint: Color, targetLens: ContextLens) -> some View {
        FerroCard {
            HStack {
                Text("vault:\(id)").font(theme.monoFont(12.5)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroCategoryTag(tag, tint: tint)
            }
            Text("\(count) \(count == 1 ? "atom" : "atoms")").font(theme.metricFont(19)).foregroundStyle(theme.textPrimary)
            HStack {
                Text(subtitle).font(.system(size: 11)).foregroundStyle(theme.textMuted).lineLimit(1)
                Spacer()
                FerroQuietButton(title: "Focus Lens") { model.selectLens(targetLens) }
            }
        }
    }
}

// MARK: - 7. Harness Installer, Rollback, Async Embedder Probes & Keychain BYO Keys

struct HarnessEmbedderView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let selectedHarness = model.detectedHarnesses.first(where: { $0.id == model.selectedHarnessId }) ?? model.detectedHarnesses.first

        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroStatusDot(label: "\(model.detectedHarnesses.count) harnesses detected", color: theme.success)
                    Text("@ferro/harness-discovery@1 · backup-preserving atomic diff install")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton(model.isProbingRuntimes ? "Probing…" : "Rescan & Probe", height: 28) {
                        model.rescanHarnesses()
                    }
                    FerroPrimaryButton(title: "Install Selected Diff", disabled: selectedHarness == nil) {
                        model.installSelectedHarness()
                    }
                }
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) {
                    FerroCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Detected AI Coding Harnesses").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Text("Select a harness to preview, install, uninstall, or roll back").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                            }
                            Spacer()
                            Text("\(model.detectedHarnesses.filter(\.installed).count) wired").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                        }

                        if !model.harnessStatusMessage.isEmpty {
                            Text(model.harnessStatusMessage)
                                .font(theme.monoFont(10.5))
                                .foregroundStyle(theme.info)
                        }

                        ScrollView {
                            VStack(spacing: 7) {
                                ForEach(model.detectedHarnesses) { item in
                                    Button {
                                        model.selectedHarnessId = item.id
                                        model.refreshHarnessBackups()
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("\(item.displayName) · \(item.configDir)")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(theme.textPrimary)
                                                    .lineLimit(1)
                                                Text("vendor: \(item.vendor) · 0 secrets read")
                                                    .font(theme.monoFont(10.5))
                                                    .foregroundStyle(theme.textMuted)
                                            }
                                            Spacer()
                                            FerroStatusDot(label: item.installed ? "Installed" : "Ready", color: item.installed ? theme.success : theme.warning)
                                        }
                                        .padding(9)
                                        .background(theme.elevated)
                                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(item.id == selectedHarness?.id ? theme.accent : theme.borderSubtle, lineWidth: 1))
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxHeight: 240)
                    }

                    if let sel = selectedHarness {
                        let liveDiff = SmartAutoDetect.diffPreviewFor(
                            harnessId: sel.id,
                            configDir: sel.configDir,
                            includeMcp: model.harnessInstallMcp,
                            includeSkill: model.harnessInstallSkill,
                            includePrimingHook: model.harnessInstallHook
                        )
                        FerroCard {
                            HStack {
                                Text("Config Diff · \(sel.displayName)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                HStack(spacing: 12) {
                                    FerroCheckbox(label: "MCP", checked: model.harnessInstallMcp) { model.harnessInstallMcp.toggle() }
                                    FerroCheckbox(label: "SKILL.md", checked: model.harnessInstallSkill) { model.harnessInstallSkill.toggle() }
                                    FerroCheckbox(label: "150-tok Hook", checked: model.harnessInstallHook) { model.harnessInstallHook.toggle() }
                                }
                            }
                            Text(liveDiff)
                                .font(theme.monoFont(11))
                                .foregroundStyle(theme.success)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.canvas)
                                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                            HStack(spacing: 8) {
                                if sel.installed {
                                    FerroQuietButton(title: "Uninstall") { model.uninstallSelectedHarness() }
                                }
                                if let latestBackup = model.harnessBackups.first {
                                    FerroQuietButton(title: "Rollback (\(latestBackup.lastPathComponent))") {
                                        model.rollbackSelectedHarness(backupURL: latestBackup)
                                    }
                                }
                                Spacer()
                                Text("\(model.harnessBackups.count) backup\(model.harnessBackups.count == 1 ? "" : "s")")
                                    .font(theme.monoFont(10))
                                    .foregroundStyle(theme.textMuted)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                // Right: Embedders, CoreML Downloader & Keychain BYO API Key Sheet
                ScrollView {
                    VStack(spacing: 14) {
                        FerroCard {
                            HStack {
                                Text("Smart Auto-Detect @ferro/embedder@1").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                FerroQuietButton(title: "BYO API Keys") { model.showByoKeySheet.toggle() }
                            }
                            Text("Choose freely between zero-download, Apple Neural Engine, CoreML, local runtimes, or Keychain BYO APIs")
                                .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)

                            ForEach(model.embedders) { opt in
                                Button {
                                    model.selectEmbedder(opt.id)
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(opt.tier) · \(opt.displayName)").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                            Text(opt.detail).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                        }
                                        Spacer()
                                        if opt.recommended {
                                            FerroCategoryTag("Recommended", tint: theme.success)
                                        } else {
                                            FerroCategoryTag(opt.footprint)
                                        }
                                    }
                                    .padding(10)
                                    .background(theme.elevated)
                                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(model.activeEmbedderId == opt.id ? theme.accent : theme.borderSubtle, lineWidth: 1))
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if model.showByoKeySheet {
                            FerroCard(highlighted: true) {
                                HStack {
                                    Text("Tier 2 BYO API Keys (macOS Keychain Only)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    FerroQuietButton(title: "Close") { model.showByoKeySheet = false }
                                }
                                Text("Keys are stored exclusively in macOS Keychain (`ai.helms.ferromemories`), never logged or written to JSON.")
                                    .font(.system(size: 11)).foregroundStyle(theme.textMuted)
                                HStack(spacing: 8) {
                                    FerroDropdown(
                                        selection: $model.selectedByoVendor,
                                        options: ByoApiVendor.allCases,
                                        label: { $0.displayName },
                                        minWidth: 140,
                                        height: 28
                                    )
                                    SecureField("Enter API key…", text: $model.byoKeyDraft)
                                        .textFieldStyle(.plain)
                                        .font(theme.monoFont(11.5))
                                        .foregroundStyle(theme.textPrimary)
                                        .padding(7)
                                        .background(theme.canvas)
                                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                                    FerroSecondaryButton("Save", highlighted: true, height: 28) { model.saveByoKey() }
                                }
                                HStack(spacing: 10) {
                                    ForEach(ByoApiVendor.allCases) { v in
                                        let set = model.hasByoKey(for: v)
                                        HStack(spacing: 4) {
                                            FerroStatusDot(label: v.displayName, color: set ? theme.success : theme.textMuted)
                                            if set {
                                                FerroQuietButton(title: "Clear") { model.deleteByoKey(for: v) }
                                            }
                                        }
                                    }
                                }
                                if !model.byoKeyStatusMessage.isEmpty {
                                    Text(model.byoKeyStatusMessage)
                                        .font(theme.monoFont(10.5))
                                        .foregroundStyle(theme.success)
                                }
                            }
                        }

                        FerroCard {
                            HStack {
                                Text("CoreML / MLX Model Status").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                FerroStatusDot(label: "Apple Silicon", color: theme.success)
                            }
                            HStack {
                                FerroDropdown(
                                    selection: Binding(
                                        get: { model.selectedCoreMlModel },
                                        set: { model.updateCoreMlModel($0) }
                                    ),
                                    options: CoreMlMlxEmbedder.catalog.map(\.id),
                                    label: { id in
                                        if let s = CoreMlMlxEmbedder.catalog.first(where: { $0.id == id }) {
                                            return "\(s.id) (\(s.approximateSizeMB) MB)"
                                        }
                                        return id
                                    },
                                    minWidth: 230,
                                    height: 28
                                )
                                Spacer()
                                FerroSecondaryButton(model.isDownloadingModel ? "Downloading…" : "Download & Verify", height: 28) {
                                    model.downloadCoreMlModel()
                                }
                            }
                            Text(model.coreMlStatusText)
                                .font(theme.monoFont(10.5))
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(18)
        }
    }
}

// MARK: - 8. Settings, 6-Theme Swatches, Pin-able Pillars, Real Help & Live Audit Log

struct SettingsCliMcpView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    private static let clockFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroSubbarTabs(selection: $model.settingsTab, options: SettingsTab.allCases, label: \.rawValue)
                    FerroStatusDot(label: model.pluginLockstepLabel, color: theme.success)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("Copy help --llms", height: 28) { model.copyHelpLlms() }
                    FerroPrimaryButton(title: "Verify All 5-Trap Gates") { model.runAll5TrapSelfCheck() }
                }
            }

            Group {
                switch model.settingsTab {
                case .workspace:
                    VStack(spacing: 14) {
                        if !model.gateVerificationSummary.isEmpty {
                            HStack {
                                FerroStatusDot(label: model.gateVerificationSummary, color: theme.success)
                                Spacer()
                                FerroQuietButton(title: "Dismiss") { model.gateVerificationSummary = "" }
                            }
                            .padding(10)
                            .background(theme.success.opacity(0.12))
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.success, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }

                        HStack(alignment: .top, spacing: 14) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Appearance (@ferro/theme@1 · 6 Live Themes)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                    ForEach(FerroThemeTokensDTO.catalog) { dto in
                                        let active = model.theme.id == dto.id
                                        Button {
                                            model.selectTheme(dto.id)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 6) {
                                                HStack(spacing: 4) {
                                                    Circle().fill(Color(ferroHex: dto.bgCanvas)).overlay(Circle().strokeBorder(theme.borderStrong, lineWidth: 0.7)).frame(width: 12, height: 12)
                                                    Circle().fill(Color(ferroHex: dto.bgSurface)).overlay(Circle().strokeBorder(theme.borderStrong, lineWidth: 0.7)).frame(width: 12, height: 12)
                                                    Circle().fill(Color(ferroHex: dto.accent)).frame(width: 12, height: 12)
                                                    Spacer()
                                                    Text(dto.isDark ? "Dark" : "Light").font(theme.monoFont(9.5)).foregroundStyle(theme.textMuted)
                                                }
                                                Text(dto.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                            }
                                            .padding(10)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(theme.elevated)
                                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(active ? theme.accent : theme.borderSubtle, lineWidth: active ? 1.5 : 1))
                                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))

                            VStack(alignment: .leading, spacing: 10) {
                                Text("Landing Mode, Pin-able Pillars & Safety").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)

                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Default Landing View").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text("Choose which surface opens on launch").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Spacer()
                                    FerroDropdown(selection: $model.defaultLanding, options: AppPillar.allCases.filter(\.isCoreWorkspacePillar), label: { $0.label }, minWidth: 150, height: 26)
                                }
                                .padding(9).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Pin-able Topbar Pillars (Overview & Settings locked)").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.textSecondary)
                                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                        ForEach(AppPillar.allCases.filter { $0.isCoreWorkspacePillar && $0 != .overview }) { pillar in
                                            FerroCheckbox(label: pillar.label, checked: model.pinnedPillars.contains(pillar)) {
                                                model.togglePillarPinned(pillar)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                }
                                .padding(10).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Tray-Only / Headless Mode").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text("Runs silently in the menu bar with window hidden").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Spacer()
                                    FerroToggleSwitch(isOn: model.trayOnlyMode) { model.trayOnlyMode.toggle() }
                                }
                                .padding(9).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Hard Security Floor & Ring-0 Sovereignty").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text("GuardedPipeline secret redaction & E_RING_VIOLATION cannot be disabled").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Spacer()
                                    FerroCategoryTag("On · Protected", tint: theme.success)
                                }
                                .padding(9).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                case .cliMcp:
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("1:1 CLI == stdio MCP (`ferro-memories`)").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text("· \(model.coreAuditOk ? "Core audit verified" : "Core audit warning")")
                                .font(theme.monoFont(11))
                                .foregroundStyle(theme.textMuted)
                            Spacer()
                            FerroSegmentedControl(selection: $model.cliViewTab, options: ["help --llms", "23 Verbs"], label: { $0 })
                        }
                        ScrollView {
                            if model.cliViewTab == "help --llms" {
                                let bytes = model.cachedHelpLlms.utf8.count
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("$ ferro-memories help --llms   (\(bytes) B)")
                                        .font(theme.monoFont(11))
                                        .foregroundStyle(theme.info)
                                    Text(model.cachedHelpLlms)
                                        .font(theme.monoFont(11))
                                        .foregroundStyle(theme.textSecondary)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Text("memories_status · memories_sync · memories_watch · memories_briefing · memories_search · memories_get · memories_why · memories_fix · memories_remember · memories_supersede · memories_pin · memories_forget · memories_graduate · memories_route_explain · memories_sleep · memories_synapse · memories_tune · memories_hygiene · memories_feedback · memories_tui · memories_mcp · memories_help_json · memories_help_llms")
                                    .font(theme.monoFont(11.5))
                                    .foregroundStyle(theme.textSecondary)
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))

                case .auditLog:
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Live CLI / MCP Policy Audit Log").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Spacer()
                            Text("\(model.liveAuditEvents.count) events").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                            if !model.liveAuditEvents.isEmpty {
                                FerroQuietButton(title: "Clear") { model.clearAuditLog() }
                            }
                        }

                        if model.liveAuditEvents.isEmpty {
                            Text("No audit events recorded yet. Actions from the app, CLI, and MCP server will appear here in real time.")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.textMuted)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            Spacer(minLength: 0)
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 6) {
                                    ForEach(model.liveAuditEvents) { ev in
                                        HStack(spacing: 10) {
                                            Text(Self.clockFmt.string(from: ev.timestamp)).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted).frame(width: 56, alignment: .leading)
                                            Text(ev.harness).font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.textPrimary).frame(width: 82, alignment: .leading)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(ev.command).font(theme.monoFont(11)).foregroundStyle(theme.info).lineLimit(1)
                                                Text(ev.detail.isEmpty ? ev.atomId : ev.detail).font(.system(size: 11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                                            }
                                            Spacer()
                                            FerroStatusDot(label: ev.ok ? "Allowed" : (ev.errorCode.isEmpty ? "Blocked" : ev.errorCode), color: ev.ok ? theme.success : theme.danger)
                                        }
                                        .padding(9)
                                        .background(theme.elevated)
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
