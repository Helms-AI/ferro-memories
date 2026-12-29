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
                    FerroStatusDot(label: "Ed25519 + BLAKE3 + MLS E2EE", color: theme.success)
                    Text("@ferro/synapse-transport@1 · Signed Atoms Only · 0 Raw Vectors")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("Test Ring-0 Block", height: 28) { model.testRing0EgressBlock() }
                    FerroSecondaryButton("Pair Peer (Invite / QR / Git)", height: 28) { model.generatePairingInvite() }
                    FerroPrimaryButton(title: "Approve All Staged") { model.approveAllAirlock() }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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

                    if !model.pairingInviteToken.isEmpty {
                        HStack {
                            Text(model.pairingInviteToken).font(theme.monoFont(11.5)).foregroundStyle(theme.success)
                            Spacer()
                            FerroQuietButton(title: "Dismiss") { model.pairingInviteToken = "" }
                        }
                        .padding(10)
                        .background(theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.success, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                    }

                    // 4 Concentric Trust Rings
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
                        // Left: 3-Gate Outbound Airlock + Live Wire Payload Inspector + Peer Corroboration Feed
                        VStack(spacing: 14) {
                            FerroCard {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("3-Gate Outbound Airlock · Daily Sleep Review").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text("Click any staged atom to audit the exact redacted & path-generalized wire payload before approval")
                                            .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Spacer()
                                    Text("\(model.airlockQueue.filter { !$0.approved }.count) pending").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                                }

                                VStack(spacing: 7) {
                                    ForEach(model.airlockQueue) { env in
                                        let isSel = env.atomHash == selectedEnv?.atomHash
                                        Button {
                                            model.selectedAirlockHash = env.atomHash
                                        } label: {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(env.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary).lineLimit(1)
                                                    Text("Ring \(env.ring) · \(env.generalizedPath) · \(env.atomHash) · \(env.signatureHex.prefix(18))…")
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

                                if let sel = selectedEnv {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text("WIRE PAYLOAD INSPECTOR (GATE 1 REDACTED · GATE 2 RELATIVE PATH · 0 RAW VECTORS)")
                                                .font(theme.monoFont(10))
                                                .foregroundStyle(theme.info)
                                            Spacer()
                                            FerroCategoryTag("vectors_omitted: true", tint: theme.success)
                                        }
                                        Text(sel.payloadJson)
                                            .font(theme.monoFont(10.5))
                                            .foregroundStyle(theme.textSecondary)
                                            .padding(9)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(theme.canvas)
                                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    }
                                }
                            }

                            FerroCard {
                                HStack {
                                    Text("Peer Roster & Merkle-DAG Corroboration Feed").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    Text("Trust: self > codeowners > corroborated(>=2) > peer > pack").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                }
                                HStack(spacing: 10) {
                                    peerRow(name: "@ryan-studio", role: "Ring 1 · Personal", detail: "Tailscale Noise · synced 2m ago", color: theme.success)
                                    peerRow(name: "@alex-studio", role: "Ring 2 · Codeowner", detail: "Corroborated G004 via refs/ferro/memories", color: theme.info)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)

                        // Right: 5 Pluggable Transports
                        FerroCard {
                            HStack {
                                Text("5 Pluggable Transports").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                Text("@ferro/synapse-transport@1").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                            }
                            ForEach(SynapseTransportKind.allCases) { kind in
                                let enabled = model.enabledTransports.contains(kind)
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(kind.displayName).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text(kind.detail).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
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
                        .frame(width: 390)
                    }
                }
                .padding(18)
            }
        }
    }

    private func peerRow(name: String, role: String, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(name).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroStatusDot(label: role, color: color)
            }
            Text(detail).font(.system(size: 11)).foregroundStyle(theme.textSecondary)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.elevated)
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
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

// MARK: - 6. Vaults & Routing Studio + Shared Rule Simulator

struct VaultsRoutingView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let trace = model.simulatorTrace
        let helmsCount = model.atoms.filter { $0.vaultId == "helms-ai" }.count
        let personalCount = model.atoms.filter { $0.vaultId == "personal" }.count
        let isolatedCount = model.atoms.filter { MemoryRouter.isIsolatedVault($0.vaultId) }.count

        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroStatusDot(label: "Layer 1 Hard Security Floor: On · Protected", color: theme.success)
                    Text("3 vaults · \(model.store.router.userRules.count) ordered rules · shared pure-Ferro route-explain")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("Test .env Secret", height: 28) {
                        model.simulatorPath = "/Users/ryan/GitHub/helms-ai/ferro-memories/.env.production"
                        model.runSimulator()
                    }
                    FerroPrimaryButton(title: model.showNewRuleForm ? "Close Builder" : "+ New Routing Rule") {
                        model.showNewRuleForm.toggle()
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Vault Inventory Deck
                    HStack(spacing: 12) {
                        vaultCard(id: "helms-ai", subtitle: "Work · Ring 2 Team Synapse", count: helmsCount, tag: "Shared", tint: theme.success, targetLens: .allWork)
                        vaultCard(id: "personal", subtitle: "Personal Cortex · Ring 1 E2EE", count: personalCount, tag: "Ring 1", tint: theme.info, targetLens: .auto)
                        vaultCard(id: "isolated-client", subtitle: "Client NDA · Zero cross-vault leakage", count: isolatedCount, tag: "Ring 0 · Isolated", tint: theme.warning, targetLens: .isolated)
                    }

                    if model.showNewRuleForm {
                        FerroCard(highlighted: true) {
                            Text("Create Ordered User Routing Rule (Layer 3)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Path Contains").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                                    TextField("e.g. clients/ or experiments/", text: $model.newRulePath)
                                        .textFieldStyle(.plain).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                                        .padding(7).background(theme.canvas)
                                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Target Vault").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                                    TextField("personal", text: $model.newRuleVault)
                                        .textFieldStyle(.plain).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                                        .padding(7).frame(width: 140).background(theme.canvas)
                                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Isolation").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                                    FerroCheckbox(label: "Isolated Vault (Ring 0)", checked: model.newRuleIsolated) { model.newRuleIsolated.toggle() }
                                        .frame(height: 30)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(" ").font(.system(size: 11))
                                    FerroSecondaryButton("Add Rule", highlighted: true, height: 30) { model.addCustomRouteRule() }
                                }
                            }
                        }
                    }

                    // Main 2-Column Precedence & Simulator
                    HStack(alignment: .top, spacing: 14) {
                        FerroCard {
                            Text("Unified 4-Layer Precedence (MemoryRouter)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text("Strict deterministic order: Security Floor -> .ferro-memories.toml -> User Rules -> Context Lenses")
                                .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Layer 1 · Hard Security Floor").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    FerroCategoryTag("On · Protected", tint: theme.success)
                                }
                                Text("Immovable GuardedPipeline redactor + blocks .env*, *.pem, *.key, .git/, and generated Rulebook projections.")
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
                                    Text("helms-ai/ferro-memories").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                }
                                Text("default_vault = \"helms-ai\" · max_ring = 2 · synapse_channel = \"helms-ai/ferro-memories\"")
                                    .font(theme.monoFont(10.5)).foregroundStyle(theme.textSecondary)
                            }
                            .padding(10).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                            ForEach(Array(model.store.router.userRules.enumerated()), id: \.element.id) { idx, rule in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("Rule #\(idx + 1) · \(rule.id) -> vault:\(rule.vaultId)").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Spacer()
                                        FerroCategoryTag(rule.isolated ? "Ring 0 · Isolated" : "Ring \(rule.ring.rawValue)", tint: rule.isolated ? theme.warning : nil)
                                    }
                                    Text("match: \(rule.pathContains.isEmpty ? "org=\(rule.gitOrg.isEmpty ? "*" : rule.gitOrg)" : rule.pathContains) · ttl=\(rule.retentionTtlDays)d · airlock=\(rule.airlockMode.rawValue)")
                                        .font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                }
                                .padding(10).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            }
                        }
                        .frame(maxWidth: .infinity)

                        FerroCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Shared Rule Simulator (route-explain)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text("Executes the identical deterministic MemoryRouter used by CLI & MCP").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                            }

                            HStack(spacing: 6) {
                                FerroQuietButton(title: "router.ferro") { model.simulatorPath = "/Users/ryan/GitHub/helms-ai/ferro-memories/src/core/router.ferro"; model.runSimulator() }
                                FerroQuietButton(title: ".env.production") { model.simulatorPath = "/Users/ryan/GitHub/helms-ai/ferro-memories/.env.production"; model.runSimulator() }
                                FerroQuietButton(title: "clients/acme") { model.simulatorPath = "/Users/ryan/clients/acme/billing.swift"; model.runSimulator() }
                                FerroQuietButton(title: "AGENTS.md") { model.simulatorPath = "AGENTS.md"; model.runSimulator() }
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

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("matched_layer: \(trace.matchedLayer)").font(theme.monoFont(11.5)).foregroundStyle(theme.info)
                                    Spacer()
                                    FerroStatusDot(label: trace.blocked ? trace.blockedReason : "vault:\(trace.vaultId) · Ring \(trace.ring)", color: trace.blocked ? theme.danger : theme.success)
                                }
                                ForEach(Array(trace.steps.enumerated()), id: \.offset) { _, step in
                                    Text("• \(step)").font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.canvas)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(trace.blocked ? theme.danger : theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(18)
            }
        }
    }

    private func vaultCard(id: String, subtitle: String, count: Int, tag: String, tint: Color, targetLens: ContextLens) -> some View {
        FerroCard {
            HStack {
                Text("vault:\(id)").font(theme.monoFont(12.5)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroCategoryTag(tag, tint: tint)
            }
            Text("\(count) \(count == 1 ? "atom" : "atoms")").font(theme.displayFont(20)).foregroundStyle(theme.textPrimary)
            HStack {
                Text(subtitle).font(.system(size: 11)).foregroundStyle(theme.textMuted).lineLimit(1)
                Spacer()
                FerroQuietButton(title: "Focus Lens") { model.selectLens(targetLens) }
            }
        }
    }
}

// MARK: - 7. Harness & Smart Embedding Setup

struct HarnessEmbedderView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let selectedHarness = model.detectedHarnesses.first(where: { $0.id == model.selectedHarnessId }) ?? model.detectedHarnesses.first

        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroStatusDot(label: "\(model.detectedHarnesses.count) harnesses detected on Apple Silicon", color: theme.success)
                    Text("@ferro/harness-discovery@1 · 0 secrets read · guided diff-preview install")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("Rescan Machine", height: 28) { model.rescanHarnesses() }
                    FerroPrimaryButton(title: "Install Selected Diff") { model.installSelectedHarness() }
                }
            }

            HStack(alignment: .top, spacing: 14) {
                // Left: Bounded Scrollable Harness List + Full Visible Config Diff Preview
                VStack(spacing: 14) {
                    FerroCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Detected AI Coding Harnesses").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Text("Select a harness to preview its MCP, Skill, and Priming Hook diff").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                            }
                            Spacer()
                            Text("\(model.detectedHarnesses.filter(\.installed).count) wired").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                        }

                        ScrollView {
                            VStack(spacing: 7) {
                                ForEach(model.detectedHarnesses) { item in
                                    Button {
                                        model.selectedHarnessId = item.id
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
                                            FerroStatusDot(label: item.installed ? "Installed" : "Ready to Wire", color: item.installed ? theme.success : theme.warning)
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
                        .frame(maxHeight: 280)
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
                                Text("Config Diff Preview · \(sel.displayName)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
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
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                // Right: Smart Auto-Detect @ferro/embedder@1 Matrix + Hardware Diagnostics
                ScrollView {
                    VStack(spacing: 14) {
                        FerroCard {
                            Text("Smart Auto-Detect @ferro/embedder@1").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text("Every available OS, local runtime, and opt-in Keychain BYO option — choose freely")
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

                        FerroCard {
                            HStack {
                                Text("Local Model & Hardware Diagnostics").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                FerroStatusDot(label: "Apple Silicon arm64", color: theme.success)
                            }
                            HStack {
                                Text("CoreML / MLX Model").font(.system(size: 12)).foregroundStyle(theme.textSecondary)
                                Spacer()
                                FerroDropdown(
                                    selection: $model.selectedCoreMlModel,
                                    options: ["bge-small-en-v1.5 (64 MB)", "nomic-embed-text-v1.5 (137 MB)", "snowflake-arctic-embed2 (268 MB)"],
                                    label: { $0 },
                                    minWidth: 230,
                                    height: 26
                                )
                            }
                            Text("Zero raw vectors ever leave this machine; peers re-embed signed Merkle-DAG atoms locally into their own chosen vector space.")
                                .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(18)
        }
    }
}

// MARK: - 8. Settings, 6-Theme Swatches, Pin-able Pillars & 1:1 CLI/MCP

struct SettingsCliMcpView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroStatusDot(label: "Plugin Lockstep: v\(FerroMemoriesConstants.version) (5/5 manifests)", color: theme.success)
                    Text("1:1 GUI == CLI == stdio MCP (20 verbs) · core audit_ok: \(model.coreAuditOk ? "true" : "false")")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("Copy help --llms", height: 28) { model.copyHelpLlms() }
                    FerroPrimaryButton(title: "Verify All 5-Trap Gates") { model.runAll5TrapSelfCheck() }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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
                        // Left: 6 Visual Theme Swatches + Workspace Customization
                        VStack(spacing: 14) {
                            FerroCard {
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
                            }

                            FerroCard {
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
                                        Text("Run silently in menu bar feeding <=150-token priming cues").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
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
                            }
                        }
                        .frame(maxWidth: .infinity)

                        // Right: 1:1 CLI == MCP Explorer + Live Policy Audit Log
                        VStack(spacing: 14) {
                            FerroCard {
                                HStack {
                                    Text("1:1 CLI == stdio MCP (`ferro-memories@helms-ai`)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    FerroSegmentedControl(selection: $model.cliViewTab, options: ["help --llms", "20 Verbs"], label: { $0 })
                                }

                                if model.cliViewTab == "help --llms" {
                                    Text("""
                                    $ ./plugin/runtime/ferro-memories help --llms   (1,067 B)
                                    ferro-memories v\(FerroMemoriesConstants.version) (1:1 CLI == stdio MCP · 20 verbs)
                                    Core:   status | sync | watch | briefing (<=150 tok)
                                    Recall: search (--budget-tokens 600) | get | why | fix
                                    Write:  remember | supersede | pin | forget | graduate
                                    Mesh:   route-explain | sleep | synapse | tui | mcp
                                    """)
                                    .font(theme.monoFont(11))
                                    .foregroundStyle(theme.textSecondary)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.canvas)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                } else {
                                    Text("memories_status · memories_sync · memories_watch · memories_briefing · memories_search · memories_get · memories_why · memories_fix · memories_remember · memories_supersede · memories_pin · memories_forget · memories_graduate · memories_route_explain · memories_sleep · memories_synapse · memories_tui · memories_mcp · memories_help_json · memories_help_llms")
                                        .font(theme.monoFont(10.5))
                                        .foregroundStyle(theme.textSecondary)
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(theme.canvas)
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                }
                            }

                            FerroCard {
                                HStack {
                                    Text("Live CLI / MCP Policy Audit Log").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    Text("\(model.auditRows.count) events").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                                }

                                VStack(spacing: 6) {
                                    ForEach(model.auditRows.prefix(6)) { row in
                                        HStack(spacing: 10) {
                                            Text(row.time).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted).frame(width: 56, alignment: .leading)
                                            Text(row.harness).font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.textPrimary).frame(width: 82, alignment: .leading)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(row.tool).font(theme.monoFont(11)).foregroundStyle(theme.info).lineLimit(1)
                                                Text(row.detail).font(.system(size: 11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                                            }
                                            Spacer()
                                            FerroStatusDot(label: row.status, color: row.blocked ? theme.danger : theme.success)
                                        }
                                        .padding(8)
                                        .background(theme.elevated)
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(18)
            }
        }
    }
}
