import FerroMemoriesKit
import SwiftUI

// MARK: - 5. Synapse Mesh & Outbound Airlock

struct SynapseMeshView: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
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
                    FerroCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("3-Gate Outbound Airlock · Daily Sleep Review").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Text("Gate 1 Redactor -> Gate 2 Path Generalizer -> Gate 3 Manual Approval (0 raw vectors)")
                                    .font(.system(size: 12)).foregroundStyle(theme.textMuted)
                            }
                            Spacer()
                            FerroSecondaryButton("Pair Peer (Invite / QR / Git)") { model.generatePairingInvite() }
                            FerroPrimaryButton(title: "Approve All") { model.approveAllAirlock() }
                        }

                        if !model.pairingInviteToken.isEmpty {
                            Text(model.pairingInviteToken)
                                .font(theme.monoFont(11.5))
                                .foregroundStyle(theme.success)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.canvas)
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }

                        ForEach(model.airlockQueue) { env in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(env.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text("Ring \(env.ring) · \(env.generalizedPath) · \(env.atomHash) · vectors_omitted=\(env.vectorBytesOmitted ? "true" : "false")")
                                        .font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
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
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }
                    }
                    .frame(maxWidth: .infinity)

                    FerroCard {
                        HStack {
                            Text("5 Pluggable Transports").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Spacer()
                            Text("@ferro/synapse-transport@1").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                        }
                        ForEach(SynapseTransportKind.allCases) { kind in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(kind.displayName).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text(kind.detail).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                                FerroStatusDot(label: kind.defaultStatus, color: theme.success)
                            }
                            .padding(9)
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

    private func ringDescription(_ ring: TrustRing) -> String {
        switch ring {
        case .ring0Subconscious: return "Local only. Raw transcripts never leave machine (E_RING_VIOLATION)."
        case .ring1Personal: return "E2EE personal cortex across your own paired devices."
        case .ring2Team: return "Redacted, path-generalized atoms in trusted team circles."
        case .ring3Ecosystem: return "Maintainer-signed public read-only framework packs."
        }
    }
}

// MARK: - 6. Vaults & Routing Studio + Shared Rule Simulator

struct VaultsRoutingView: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        @Bindable var bindable = model
        let trace = model.simulatorTrace

        HStack(alignment: .top, spacing: 14) {
            FerroCard {
                Text("Unified 4-Layer Precedence (MemoryRouter)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Text("Deterministic order: Security Floor -> .ferro-memories.toml -> User Rules -> Context Lenses")
                    .font(.system(size: 12)).foregroundStyle(theme.textMuted)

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

                ForEach(model.store.router.userRules) { rule in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Rule · \(rule.id) -> vault:\(rule.vaultId)").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Spacer()
                            FerroCategoryTag(rule.isolated ? "Ring 0 · Isolated" : "Ring \(rule.ring.rawValue)", tint: rule.isolated ? theme.warning : nil)
                        }
                        Text("ttl=\(rule.retentionTtlDays)d · airlock=\(rule.airlockMode.rawValue) · isolated=\(rule.isolated ? "true" : "false")")
                            .font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                    }
                    .padding(10)
                    .background(theme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                }
            }
            .frame(maxWidth: .infinity)

            FerroCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shared Rule Simulator (route-explain)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                        Text("Executes the same MemoryRouter used by CLI & MCP").font(.system(size: 12)).foregroundStyle(theme.textMuted)
                    }
                    Spacer()
                    FerroSecondaryButton(model.simulatorPath.contains(".env") ? "Test router.ferro" : "Test .env Secret") {
                        model.toggleSimulatorEnvExample()
                    }
                }
                Text("Target File Path").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.textSecondary)
                HStack {
                    TextField("Enter path to simulate…", text: $bindable.simulatorPath)
                        .textFieldStyle(.plain)
                        .font(theme.monoFont(12))
                        .foregroundStyle(theme.textPrimary)
                        .padding(8)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                        .onSubmit { model.runSimulator() }
                    FerroPrimaryButton(title: "Simulate") { model.runSimulator() }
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
                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
            }
            .frame(maxWidth: .infinity)
        }
        .padding(18)
    }
}

// MARK: - 7. Harness & Smart Embedding Setup

struct HarnessEmbedderView: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        let selectedHarness = model.detectedHarnesses.first(where: { $0.id == model.selectedHarnessId }) ?? model.detectedHarnesses.first

        HStack(alignment: .top, spacing: 14) {
            FerroCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Detected Harnesses (@ferro/harness-discovery@1)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                        Text("1-click install with config diff preview (MCP + Skill + 150-tok Priming Hook)")
                            .font(.system(size: 12)).foregroundStyle(theme.textMuted)
                    }
                    Spacer()
                    FerroPrimaryButton(title: "Install Selected Diff") { model.installSelectedHarness() }
                }

                ForEach(model.detectedHarnesses) { item in
                    Button {
                        model.selectedHarnessId = item.id
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(item.displayName) · \(item.configDir)").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Text("vendor: \(item.vendor) · 0 secrets read").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                            }
                            Spacer()
                            FerroStatusDot(label: item.installed ? "Installed" : "Ready to Wire", color: item.installed ? theme.success : theme.warning)
                        }
                        .padding(10)
                        .background(theme.elevated)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(item.id == selectedHarness?.id ? theme.accent : theme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                    }
                    .buttonStyle(.plain)
                }

                if let sel = selectedHarness {
                    Text(sel.diffPreview)
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.success)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.canvas)
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                }
            }
            .frame(maxWidth: .infinity)

            FerroCard {
                Text("Smart Auto-Detect @ferro/embedder@1").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Text("All detected OS, local runtime, and opt-in Keychain BYO options").font(.system(size: 12)).foregroundStyle(theme.textMuted)

                ForEach(model.embedders) { opt in
                    Button {
                        model.selectEmbedder(opt.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(opt.tier) · \(opt.displayName)").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Text(opt.detail).font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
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
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(18)
    }
}

// MARK: - 8. Settings, Landing Modes, Themes & CLI/MCP

struct SettingsCliMcpView: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            FerroCard {
                Text("Appearance (@ferro/theme@1 · 6 Themes) & Landing Mode")
                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(FerroThemeTokensDTO.catalog) { dto in
                        FerroSecondaryButton(dto.name, highlighted: model.theme.id == dto.id) {
                            model.selectTheme(dto.id)
                        }
                    }
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tray-Only / Headless Mode").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                        Text("Run silently in menu bar feeding <=150-token priming cues").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                    }
                    Spacer()
                    FerroToggleSwitch(isOn: model.trayOnlyMode) { model.trayOnlyMode.toggle() }
                }
                .padding(10).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rulebook Graduation Synergy (memories graduate)").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                        Text("Promote recurring Gotcha/Preference atoms into .rules/").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                    }
                    Spacer()
                    FerroToggleSwitch(isOn: model.rulebookGraduateEnabled) { model.rulebookGraduateEnabled.toggle() }
                }
                .padding(10).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hard Security Floor & Ring-0 Sovereignty").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                        Text("GuardedPipeline secret redaction & E_RING_VIOLATION cannot be disabled").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                    }
                    Spacer()
                    FerroCategoryTag("On · Protected", tint: theme.success)
                }
                .padding(10).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
            }
            .frame(maxWidth: .infinity)

            FerroCard {
                HStack {
                    Text("Universal Plugin & 1:1 CLI == stdio MCP").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                    Spacer()
                    FerroCategoryTag("v\(FerroMemoriesConstants.version)")
                }
                Text("""
                $ ./plugin/runtime/ferro-memories help --llms
                ferro-memories v\(FerroMemoriesConstants.version) (1:1 CLI == stdio MCP · 20 verbs)
                Core: status | sync | watch | briefing (<=150 tok)
                Recall: search (--budget-tokens 600) | get | why | fix
                Write: remember | supersede | pin | forget | graduate
                Mesh: route-explain | sleep | synapse | tui | mcp
                """)
                .font(theme.monoFont(11))
                .foregroundStyle(theme.textSecondary)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                Text("Pure-Ferro MVU Core Audit Status: \(model.coreAuditOk ? "audit_ok: true" : "warning")")
                    .font(theme.monoFont(11.5))
                    .foregroundStyle(model.coreAuditOk ? theme.success : theme.warning)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(18)
    }
}
