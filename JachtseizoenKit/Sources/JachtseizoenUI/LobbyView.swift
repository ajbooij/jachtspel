import SwiftUI
import JachtseizoenCore

public struct LobbyView: View {
    @Bindable var viewModel: AppViewModel
    let session: GameSessionState
    @State private var copiedCode = false

    public init(viewModel: AppViewModel, session: GameSessionState) {
        self.viewModel = viewModel
        self.session = session
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                topBar
                roomCodeCard
                playersCard
                settingsCard
                startFooter
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 26)
        }
        .background(JachtTheme.background.ignoresSafeArea())
    }

    private var topBar: some View {
        HStack {
            Button {
                Task { await viewModel.leaveSession() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                    Text("Terug")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(JachtTheme.textSecondary)
            }
            .buttonStyle(.plain)

            Spacer()

            if viewModel.isSimulationMode {
                RoleBadge(text: "SIMULATIE", color: JachtTheme.fugitiveOrange, systemImage: "cpu")
            } else {
                RoleBadge(text: "LIVE LOBBY", color: JachtTheme.hunterCyan, systemImage: "wifi")
            }

            Spacer()

            Button {
                viewModel.showRulesSheet = true
            } label: {
                Image(systemName: "book.closed")
                    .font(.headline)
                    .foregroundStyle(JachtTheme.textSecondary)
            }
            .buttonStyle(.plain)
        }
    }

    private var roomCodeCard: some View {
        TacticalCard(borderColor: JachtTheme.hunterCyan.opacity(0.35)) {
            VStack(spacing: 10) {
                Text("SPELCODE")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(JachtTheme.textMuted)
                    .tracking(1.4)

                Text(session.roomCode)
                    .font(.system(size: 38, weight: .black, design: .monospaced))
                    .tracking(5)
                    .foregroundStyle(.white)

                Button {
                    JachtTheme.copyToClipboard(session.roomCode)
                    copiedCode = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copiedCode = false
                    }
                } label: {
                    Label(copiedCode ? "Code gekopieerd!" : "Kopieer code", systemImage: copiedCode ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(copiedCode ? JachtTheme.successGreen : JachtTheme.hunterCyan)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background((copiedCode ? JachtTheme.successGreen : JachtTheme.hunterCyan).opacity(0.14))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var playersCard: some View {
        let fugitiveCount = session.players.filter { $0.role == .fugitive }.count
        let hunterCount = session.players.filter { $0.role == .hunter }.count

        return TacticalCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("SPELERS (\(session.players.count))")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(JachtTheme.textMuted)
                        .tracking(1)
                    Spacer()
                    HStack(spacing: 6) {
                        RoleBadge(text: "\(fugitiveCount) VLUCHT.", color: JachtTheme.fugitiveOrange)
                        RoleBadge(text: "\(hunterCount) JAGER\(hunterCount == 1 ? "" : "S")", color: JachtTheme.hunterCyan)
                    }
                }

                ForEach(session.players) { player in
                    let isSelf = player.id == viewModel.localPlayerId
                    let canEdit = viewModel.isLocalHost || isSelf
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill((player.role == .fugitive ? JachtTheme.fugitiveOrange : JachtTheme.hunterCyan).opacity(0.2))
                                .frame(width: 38, height: 38)
                            Image(systemName: player.role == .fugitive ? "figure.run" : "scope")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(player.role == .fugitive ? JachtTheme.fugitiveOrange : JachtTheme.hunterCyan)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(player.name)
                                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                                    .foregroundStyle(.white)
                                Circle()
                                    .fill(player.isConnected ? JachtTheme.successGreen : JachtTheme.textMuted)
                                    .frame(width: 7, height: 7)
                                if isSelf {
                                    Text("(jij)")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(JachtTheme.textMuted)
                                }
                                if player.isHost {
                                    Image(systemName: "crown.fill")
                                        .font(.caption2)
                                        .foregroundStyle(JachtTheme.warningAmber)
                                }
                            }
                            HStack(spacing: 6) {
                                Text(player.role.displayName)
                                    .font(.caption)
                                    .foregroundStyle(player.role == .fugitive ? JachtTheme.fugitiveOrange : JachtTheme.hunterCyan)
                                if !viewModel.isSimulationMode {
                                    Text(player.hasLocation ? "• 📍 GPS" : "• ⏳ Geen GPS")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(player.hasLocation ? JachtTheme.successGreen : JachtTheme.warningAmber)
                                }
                            }
                        }

                        Spacer()

                        if canEdit {
                            Button {
                                let nextRole: PlayerRole = (player.role == .fugitive) ? .hunter : .fugitive
                                viewModel.assignRole(playerId: player.id, role: nextRole)
                            } label: {
                                Text(player.role == .fugitive ? "Maak Jager" : "Maak Vlucht.")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(JachtTheme.surfaceElevated)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule().stroke(JachtTheme.stroke, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var settingsCard: some View {
        let isHost = viewModel.isLocalHost
        let settings = session.settings

        return TacticalCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("SPELINSTELLINGEN")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(JachtTheme.textMuted)
                        .tracking(1)
                    Spacer()
                    if !isHost {
                        Text("Alleen spelleider")
                            .font(.caption2)
                            .foregroundStyle(JachtTheme.textMuted)
                    }
                }

                // Presets
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(GamePreset.allCases) { preset in
                        let selected = settings.preset == preset
                        Button {
                            if isHost {
                                viewModel.applyPreset(preset)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(preset.displayName)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(selected ? .white : JachtTheme.textSecondary)
                                Text(preset.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(selected ? JachtTheme.fugitiveOrange : JachtTheme.textMuted)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(selected ? JachtTheme.fugitiveOrange.opacity(0.18) : JachtTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(selected ? JachtTheme.fugitiveOrange : JachtTheme.stroke, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!isHost)
                    }
                }

                Divider().overlay(JachtTheme.stroke)

                settingRow(
                    title: "Totale speeltijd",
                    value: GeoMath.formatDuration(TimeInterval(settings.gameDurationSeconds)),
                    icon: "clock.fill",
                    canEdit: isHost,
                    onMinus: {
                        var copy = settings
                        copy.preset = nil
                        copy.gameDurationSeconds = max(300, copy.gameDurationSeconds - (copy.gameDurationSeconds <= 3600 ? 300 : 1800))
                        viewModel.updateSettings(copy)
                    },
                    onPlus: {
                        var copy = settings
                        copy.preset = nil
                        copy.gameDurationSeconds = min(28800, copy.gameDurationSeconds + (copy.gameDurationSeconds < 3600 ? 300 : 1800))
                        viewModel.updateSettings(copy)
                    }
                )

                settingRow(
                    title: "Voorsprong vluchteling",
                    value: GeoMath.formatDuration(TimeInterval(settings.headStartSeconds)),
                    icon: "figure.run",
                    canEdit: isHost,
                    onMinus: {
                        var copy = settings
                        copy.preset = nil
                        copy.headStartSeconds = max(0, copy.headStartSeconds - (copy.headStartSeconds <= 120 ? 30 : 300))
                        viewModel.updateSettings(copy)
                    },
                    onPlus: {
                        var copy = settings
                        copy.preset = nil
                        copy.headStartSeconds = min(3600, copy.headStartSeconds + (copy.headStartSeconds < 120 ? 30 : 300))
                        viewModel.updateSettings(copy)
                    }
                )

                settingRow(
                    title: "GPS ping-interval",
                    value: GeoMath.formatDuration(TimeInterval(settings.pingIntervalSeconds)),
                    icon: "dot.radiowaves.left.and.right",
                    canEdit: isHost,
                    onMinus: {
                        var copy = settings
                        copy.preset = nil
                        copy.pingIntervalSeconds = max(10, copy.pingIntervalSeconds - (copy.pingIntervalSeconds <= 120 ? 10 : 60))
                        viewModel.updateSettings(copy)
                    },
                    onPlus: {
                        var copy = settings
                        copy.preset = nil
                        copy.pingIntervalSeconds = min(1800, copy.pingIntervalSeconds + (copy.pingIntervalSeconds < 120 ? 10 : 60))
                        viewModel.updateSettings(copy)
                    }
                )

                VStack(alignment: .leading, spacing: 8) {
                    settingRow(
                        title: "Vangststraal",
                        value: settings.catchRadiusDisplayText,
                        icon: "target",
                        canEdit: isHost,
                        onMinus: {
                            var copy = settings
                            copy.preset = nil
                            copy.catchRadiusMeters = max(0, copy.catchRadiusMeters - 10)
                            viewModel.updateSettings(copy)
                        },
                        onPlus: {
                            var copy = settings
                            copy.preset = nil
                            copy.catchRadiusMeters = min(250, copy.catchRadiusMeters == 0 ? 10 : copy.catchRadiusMeters + 10)
                            viewModel.updateSettings(copy)
                        }
                    )

                    HStack(spacing: 6) {
                        ForEach([(0, "✋ Tikken"), (10, "10 m"), (25, "25 m"), (50, "50 m"), (100, "100 m")], id: \.0) { option in
                            let selected = settings.catchRadiusMeters == option.0
                            Button {
                                var copy = settings
                                copy.preset = nil
                                copy.catchRadiusMeters = option.0
                                viewModel.updateSettings(copy)
                            } label: {
                                Text(option.1)
                                    .font(.caption2.weight(.bold))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(selected ? JachtTheme.fugitiveOrange.opacity(0.22) : JachtTheme.surfaceElevated)
                                    .foregroundStyle(selected ? JachtTheme.fugitiveOrange : JachtTheme.textSecondary)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(selected ? JachtTheme.fugitiveOrange : JachtTheme.stroke, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(!isHost)
                            .opacity(isHost ? 1 : 0.55)
                        }
                    }
                }

                settingRow(
                    title: "Max. voertuigtijd",
                    value: "\(settings.maxVehicleMinutes) min",
                    icon: "car.fill",
                    canEdit: isHost,
                    onMinus: {
                        var copy = settings
                        copy.preset = nil
                        copy.maxVehicleMinutes = max(5, copy.maxVehicleMinutes - 5)
                        viewModel.updateSettings(copy)
                    },
                    onPlus: {
                        var copy = settings
                        copy.preset = nil
                        copy.maxVehicleMinutes = min(60, copy.maxVehicleMinutes + 5)
                        viewModel.updateSettings(copy)
                    }
                )

                Toggle(isOn: Binding(
                    get: { settings.showHuntersToFugitive },
                    set: { newValue in
                        var copy = settings
                        copy.preset = nil
                        copy.showHuntersToFugitive = newValue
                        viewModel.updateSettings(copy)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Vluchteling ziet jagers")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("Uit = klassieke StukTV-regels")
                            .font(.caption2)
                            .foregroundStyle(JachtTheme.textMuted)
                    }
                }
                .tint(JachtTheme.fugitiveOrange)
                .disabled(!isHost)

                Toggle(isOn: Binding(
                    get: { settings.randomChallengesEnabled },
                    set: { newValue in
                        var copy = settings
                        copy.preset = nil
                        copy.randomChallengesEnabled = newValue
                        viewModel.updateSettings(copy)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Random opdrachten (Eva's regels)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("Haan, duif, hond, kat — allemaal heel hard!")
                            .font(.caption2)
                            .foregroundStyle(JachtTheme.textMuted)
                    }
                }
                .tint(Color(hex: 0xBF5AF2))
                .disabled(!isHost)
            }
        }
    }

    private func settingRow(
        title: String,
        value: String,
        icon: String,
        canEdit: Bool,
        onMinus: @escaping () -> Void,
        onPlus: @escaping () -> Void
    ) -> some View {
        HStack {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(JachtTheme.textSecondary)
            Spacer()
            if canEdit {
                HStack(spacing: 8) {
                    Button(action: onMinus) {
                        Image(systemName: "minus")
                            .font(.caption.weight(.bold))
                            .frame(width: 28, height: 28)
                            .background(JachtTheme.surfaceElevated)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Text(value)
                        .font(.system(.subheadline, design: .monospaced).weight(.bold))
                        .foregroundStyle(.white)
                        .frame(minWidth: 66, alignment: .center)

                    Button(action: onPlus) {
                        Image(systemName: "plus")
                            .font(.caption.weight(.bold))
                            .frame(width: 28, height: 28)
                            .background(JachtTheme.surfaceElevated)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text(value)
                    .font(.system(.subheadline, design: .monospaced).weight(.bold))
                    .foregroundStyle(.white)
            }
        }
    }

    private var startFooter: some View {
        VStack(spacing: 10) {
            if viewModel.isLocalHost {
                if !viewModel.canStartGame {
                    Text("Wijs minimaal 1 Vluchteling en 1 Jager toe om te starten.")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(JachtTheme.warningAmber)
                        .multilineTextAlignment(.center)
                }
                Button {
                    viewModel.startGame()
                } label: {
                    Label("START JACHT", systemImage: "flame.fill")
                }
                .buttonStyle(JachtPrimaryButtonStyle(color: viewModel.canStartGame ? JachtTheme.fugitiveOrange : .gray))
                .disabled(!viewModel.canStartGame)
            } else {
                TacticalCard(padding: 14) {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Wachten tot de spelleider het spel start...")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(JachtTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}
