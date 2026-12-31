import SwiftUI
import JachtseizoenCore

public struct HomeView: View {
    @Bindable var viewModel: AppViewModel
    @State private var roomCodeInput = ""
    @State private var selectedSimRole: PlayerRole = .hunter
    @State private var selectedSimPreset: GamePreset = .demoSneltest
    @State private var showServerSettings = false

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                headerSection

                if let code = viewModel.resumableRoomCode {
                    resumableSessionCard(code: code)
                }

                TacticalCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("JOUW SPELERSNAAM", systemImage: "person.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(JachtTheme.textMuted)
                            .tracking(0.8)

                        TextField("Bijv. Bram, Lisa...", text: $viewModel.playerName)
                            .textFieldStyle(.plain)
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(JachtTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(JachtTheme.stroke, lineWidth: 1)
                            )
                    }
                }

                simulationCard

                multiplayerCard

                serverSettingsCard

                Button {
                    viewModel.showRulesSheet = true
                } label: {
                    Label("Spelregels & StukTV-format bekijken", systemImage: "book.closed.fill")
                }
                .buttonStyle(JachtSecondaryButtonStyle(tint: JachtTheme.textSecondary))
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(
            RadialGradient(
                colors: [JachtTheme.fugitiveOrange.opacity(0.18), JachtTheme.background],
                center: .top,
                startRadius: 20,
                endRadius: 420
            )
            .ignoresSafeArea()
        )
    }

    private var headerSection: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(JachtTheme.fugitiveOrange.opacity(0.14))
                    .frame(width: 84, height: 84)
                Circle()
                    .stroke(JachtTheme.fugitiveOrange.opacity(0.45), lineWidth: 1.5)
                    .frame(width: 68, height: 68)
                Image(systemName: "scope")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(JachtTheme.fugitiveOrange)
            }

            Text("JACHTSEIZOEN")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .tracking(2)
                .foregroundStyle(.white)

            Text("De ultieme klopjacht met live GPS-pings")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(JachtTheme.textSecondary)
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private func resumableSessionCard(code: String) -> some View {
        TacticalCard(padding: 14, borderColor: JachtTheme.warningAmber.opacity(0.5)) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(JachtTheme.warningAmber)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Vorige sessie hervatten")
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .foregroundStyle(.white)
                    Text("Kamer \(code)")
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .foregroundStyle(JachtTheme.warningAmber)
                }

                Spacer()

                Button {
                    Task { await viewModel.reconnectOnline() }
                } label: {
                    Text("Hervat")
                        .font(.caption.weight(.black))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(JachtTheme.warningAmber)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isConnecting)

                Button {
                    viewModel.clearResumableSession()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(JachtTheme.textMuted)
                        .padding(6)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var simulationCard: some View {
        TacticalCard(borderColor: JachtTheme.fugitiveOrange.opacity(0.35)) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("Direct testen (Simulatie)")
                                .font(.system(.headline, design: .rounded).weight(.bold))
                                .foregroundStyle(.white)
                            RoleBadge(text: "OFFLINE", color: JachtTheme.fugitiveOrange)
                        }
                        Text("Speel solo in Utrecht Centrum met AI-spelers")
                            .font(.caption)
                            .foregroundStyle(JachtTheme.textSecondary)
                    }
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Speel als")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(JachtTheme.textMuted)
                    Picker("Rol", selection: $selectedSimRole) {
                        Text("Jager").tag(PlayerRole.hunter)
                        Text("Vluchteling").tag(PlayerRole.fugitive)
                    }
                    .pickerStyle(.segmented)
                }

                HStack(spacing: 8) {
                    ForEach([GamePreset.demoSneltest, .evasRegels, .snelPotje, .stukTVKlassiek]) { preset in
                        Button {
                            selectedSimPreset = preset
                        } label: {
                            Text(
                                preset == .demoSneltest ? "Demo"
                                : (preset == .evasRegels ? "Eva's" : (preset == .snelPotje ? "1 uur" : "4 uur"))
                            )
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(selectedSimPreset == preset ? JachtTheme.fugitiveOrange.opacity(0.24) : JachtTheme.surfaceElevated)
                                .foregroundStyle(selectedSimPreset == preset ? JachtTheme.fugitiveOrange : JachtTheme.textSecondary)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(selectedSimPreset == preset ? JachtTheme.fugitiveOrange : JachtTheme.stroke, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    Task {
                        await viewModel.startSimulation(asRole: selectedSimRole, preset: selectedSimPreset)
                    }
                } label: {
                    Label("Simulatiemodus starten", systemImage: "play.fill")
                }
                .buttonStyle(JachtPrimaryButtonStyle(color: JachtTheme.fugitiveOrange))
            }
        }
    }

    private var multiplayerCard: some View {
        TacticalCard(borderColor: JachtTheme.hunterCyan.opacity(0.32)) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("Live Multiplayer")
                                .font(.system(.headline, design: .rounded).weight(.bold))
                                .foregroundStyle(.white)
                            RoleBadge(text: "GPS LIVE", color: JachtTheme.hunterCyan)
                        }
                        Text("Maak een kamer of doe mee met een 6-teken spelcode")
                            .font(.caption)
                            .foregroundStyle(JachtTheme.textSecondary)
                    }
                    Spacer()
                }

                Button {
                    Task { await viewModel.createOnlineRoom() }
                } label: {
                    if viewModel.isConnecting {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                            Text("Verbinden...")
                        }
                    } else {
                        Label("Nieuw Live Spel Maken", systemImage: "plus.circle.fill")
                    }
                }
                .buttonStyle(JachtPrimaryButtonStyle(color: JachtTheme.hunterCyan))
                .disabled(viewModel.isConnecting)

                Divider().overlay(JachtTheme.stroke)

                HStack(spacing: 10) {
                    TextField("SPELCODE", text: $roomCodeInput)
                        .font(.system(.headline, design: .monospaced).weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(JachtTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(JachtTheme.stroke, lineWidth: 1)
                        )
                        #if os(iOS)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        #endif
                        .onChange(of: roomCodeInput) { _, newValue in
                            let filtered = String(newValue.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(6))
                            if filtered != newValue {
                                roomCodeInput = filtered
                            }
                        }

                    Button {
                        Task { await viewModel.joinOnlineRoom(code: roomCodeInput) }
                    } label: {
                        Text("Deelnemen")
                            .font(.system(.subheadline, design: .rounded).weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 13)
                            .background(roomCodeInput.count >= 4 ? JachtTheme.surfaceElevated : JachtTheme.surfaceElevated.opacity(0.45))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(roomCodeInput.count >= 4 ? JachtTheme.hunterCyan.opacity(0.6) : JachtTheme.stroke, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(roomCodeInput.count < 4 || viewModel.isConnecting)
                }
            }
        }
    }

    private var serverSettingsCard: some View {
        TacticalCard(padding: 14) {
            DisclosureGroup(isExpanded: $showServerSettings) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("WebSocket-adres van je Jachtseizoen-server")
                        .font(.caption)
                        .foregroundStyle(JachtTheme.textMuted)
                        .padding(.top, 6)

                    TextField("ws://localhost:8765/ws", text: $viewModel.serverURLString)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(11)
                        .background(JachtTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif

                    HStack(spacing: 10) {
                        Button {
                            Task { await viewModel.checkServerHealth() }
                        } label: {
                            if viewModel.isCheckingHealth {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Label("Verbinding testen", systemImage: "antenna.radiowaves.left.and.right")
                            }
                        }
                        .buttonStyle(JachtSecondaryButtonStyle(tint: JachtTheme.hunterCyan))
                    }

                    if let health = viewModel.serverHealthMessage {
                        Text(health)
                            .font(.caption)
                            .foregroundStyle(health.contains("online") ? JachtTheme.successGreen : JachtTheme.fugitiveOrange)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "server.rack")
                        .foregroundStyle(JachtTheme.textSecondary)
                    Text("Serverinstellingen")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(.white)
                    Spacer()
                }
            }
            .tint(JachtTheme.textSecondary)
        }
    }
}
