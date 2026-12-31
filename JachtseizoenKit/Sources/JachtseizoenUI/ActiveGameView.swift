import SwiftUI
import JachtseizoenCore

public struct ActiveGameView: View {
    @Bindable var viewModel: AppViewModel
    let session: GameSessionState
    @State private var showExitConfirm = false

    public init(viewModel: AppViewModel, session: GameSessionState) {
        self.viewModel = viewModel
        self.session = session
    }

    private var isHeadStart: Bool { session.phase == .headStart }
    private var roleColor: Color {
        viewModel.localRole == .fugitive ? JachtTheme.fugitiveOrange : JachtTheme.hunterCyan
    }

    public var body: some View {
        ZStack {
            TacticalMapView(
                session: session,
                localPlayerId: viewModel.localPlayerId,
                fugitiveLiveLocation: viewModel.fugitiveLiveLocation,
                now: viewModel.now,
                selectedPing: viewModel.selectedPingForMap,
                centerTrigger: viewModel.centerMapTrigger
            )
            .ignoresSafeArea()

            VStack(spacing: 10) {
                topHUD

                if session.fugitives.count > 1 {
                    fugitivesStrip
                }

                if viewModel.isSimulationMode {
                    simulationStrip
                }

                if viewModel.isDisconnectedOnline {
                    reconnectBanner
                }

                if session.phase == .hunting && session.settings.randomChallengesEnabled {
                    challengeCard(session.activeChallenge)
                }

                if let pending = session.pendingCatch {
                    pendingCatchBanner(pending)
                }

                Spacer()

                bottomHUD
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .confirmationDialog("Spel verlaten?", isPresented: $showExitConfirm, titleVisibility: .visible) {
            if viewModel.isLocalHost {
                Button("Spel voor iedereen stoppen", role: .destructive) {
                    viewModel.endGameEarly()
                }
            }
            Button("Kamer verlaten", role: .destructive) {
                Task { await viewModel.leaveSession() }
            }
            Button("Annuleren", role: .cancel) {}
        }
    }

    private var topHUD: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center) {
                RoleBadge(
                    text: (viewModel.localRole == .fugitive && viewModel.localPlayer?.isCaught == true)
                        ? "GEPAKT"
                        : viewModel.localRole.uppercaseLabel,
                    color: (viewModel.localRole == .fugitive && viewModel.localPlayer?.isCaught == true)
                        ? JachtTheme.alertRed
                        : roleColor,
                    systemImage: viewModel.localRole == .fugitive ? "figure.run" : "scope"
                )

                Spacer()

                RoleBadge(
                    text: isHeadStart ? "VOORSPRONG" : "DE JACHT",
                    color: isHeadStart ? JachtTheme.warningAmber : JachtTheme.fugitiveOrange,
                    systemImage: isHeadStart ? "hourglass" : "flame.fill"
                )

                Spacer()

                Button {
                    showExitConfirm = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(JachtTheme.surfaceElevated.opacity(0.9))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isHeadStart ? "VOORSPRONG EINDIGT OVER" : "RESTERENDE SPEELTIJD")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(JachtTheme.textMuted)
                        .tracking(0.8)

                    Text(
                        GeoMath.formatDuration(
                            isHeadStart
                                ? session.remainingHeadStart(at: viewModel.now)
                                : session.remainingGameTime(at: viewModel.now)
                        )
                    )
                    .font(.system(size: 30, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isHeadStart ? JachtTheme.warningAmber : .white)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(isHeadStart ? "EERSTE PING" : "VOLGENDE PING")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(JachtTheme.textMuted)
                        .tracking(0.8)

                    Text(GeoMath.formatDuration(session.remainingUntilNextPing(at: viewModel.now)))
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(JachtTheme.fugitiveOrange)
                }
            }

            pingProgressBar
        }
        .padding(14)
        .background(JachtTheme.background.opacity(0.88))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(JachtTheme.stroke, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }

    private var pingProgressBar: some View {
        let total = max(
            1.0,
            Double(isHeadStart ? max(1, session.settings.headStartSeconds) : max(1, session.settings.pingIntervalSeconds))
        )
        let remaining = session.remainingUntilNextPing(at: viewModel.now)
        let progress = max(0.0, min(1.0, 1.0 - (remaining / total)))

        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(isHeadStart ? JachtTheme.warningAmber : JachtTheme.fugitiveOrange)
                    .frame(width: geo.size.width * progress)
                    .animation(.linear(duration: 0.3), value: progress)
            }
        }
        .frame(height: 5)
    }

    private var simulationStrip: some View {
        HStack(spacing: 8) {
            Image(systemName: "speedometer")
                .font(.caption.weight(.bold))
                .foregroundStyle(JachtTheme.fugitiveOrange)

            ForEach([1.0, 5.0, 10.0, 30.0], id: \.self) { speed in
                Button {
                    viewModel.setSimulationSpeed(speed)
                } label: {
                    Text("\(Int(speed))×")
                        .font(.caption2.weight(.black))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(viewModel.simulationSpeed == speed ? JachtTheme.fugitiveOrange : JachtTheme.surfaceElevated)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if session.phase == .hunting {
                Button {
                    viewModel.triggerManualPing()
                } label: {
                    Label("Nu pingen", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(JachtTheme.hunterCyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(JachtTheme.hunterCyan.opacity(0.15))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.simulateCatchProximity()
                } label: {
                    Text("Test vangst")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(JachtTheme.alertRed)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(JachtTheme.alertRed.opacity(0.15))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(JachtTheme.background.opacity(0.84))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(JachtTheme.fugitiveOrange.opacity(0.35), lineWidth: 1))
    }

    private var reconnectBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(JachtTheme.warningAmber)

            Text("Verbinding verbroken")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)

            Spacer()

            Button {
                Task { await viewModel.reconnectOnline() }
            } label: {
                Text("Opnieuw verbinden")
                    .font(.caption2.weight(.black))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(JachtTheme.warningAmber)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(JachtTheme.surfaceElevated.opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(JachtTheme.warningAmber.opacity(0.55), lineWidth: 1)
        )
    }

    private func challengeCard(_ challenge: ChallengeRecord?) -> some View {
        let purple = Color(hex: 0xBF5AF2)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                RoleBadge(text: "EVA'S OPDRACHT", color: purple, systemImage: "theatermasks.fill")
                Spacer()
                if let challenge, challenge.completedAt == nil {
                    Button {
                        viewModel.completeChallenge()
                    } label: {
                        Text("Uitgevoerd")
                            .font(.caption2.weight(.black))
                            .foregroundStyle(JachtTheme.successGreen)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(JachtTheme.successGreen.opacity(0.18))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    viewModel.triggerChallenge()
                } label: {
                    Text(challenge == nil ? "Trek opdracht" : "Nieuwe")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(purple.opacity(0.28))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            if let challenge {
                if let doneBy = challenge.completedByName {
                    Text("✅ Uitgevoerd door \(doneBy): \(challenge.text)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(JachtTheme.textSecondary)
                } else {
                    Text(challenge.text)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                }
            } else {
                Text("Nog geen opdracht actief — trek er één of wacht op de volgende ping!")
                    .font(.caption)
                    .foregroundStyle(JachtTheme.textSecondary)
            }
        }
        .padding(12)
        .background(Color(hex: 0x1C1226).opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(purple.opacity(0.55), lineWidth: 1.5)
        )
    }

    private var fugitivesStrip: some View {
        let freeCount = session.uncaughtFugitives.count
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("\(freeCount)/\(session.fugitives.count) vrij")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(JachtTheme.textMuted)
                ForEach(session.fugitives) { fug in
                    Text("\(fug.name)\(fug.isCaught ? " ✓" : "")")
                        .font(.caption2.weight(.bold))
                        .strikethrough(fug.isCaught)
                        .foregroundStyle(fug.isCaught ? JachtTheme.textMuted : .white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(JachtTheme.surfaceElevated)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(fug.isCaught ? JachtTheme.stroke : JachtTheme.fugitiveOrange.opacity(0.6), lineWidth: 1))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(JachtTheme.background.opacity(0.86))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(JachtTheme.stroke, lineWidth: 1))
    }

    private func pendingCatchBanner(_ pending: CatchRequest) -> some View {
        let isTarget = pending.targetFugitiveId.map { $0 == viewModel.localPlayerId } ?? (viewModel.localRole == .fugitive)
        let targetSuffix = (pending.targetFugitiveName != nil && session.fugitives.count > 1)
            ? " (\(pending.targetFugitiveName!))"
            : ""
        return Button {
            viewModel.showCatchSheet = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isTarget ? "VANGST GEMELD — BEVESTIG NU" : "VANGSTMELDING OPEN\(targetSuffix)")
                        .font(.caption.weight(.black))
                        .tracking(0.8)
                        .foregroundStyle(.white)
                    Text("\(pending.hunterName) wacht op reactie • Tik om te openen")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.85))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            }
            .padding(14)
            .background(JachtTheme.alertRed)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: JachtTheme.alertRed.opacity(0.5), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
    }

    private var bottomHUD: some View {
        VStack(spacing: 10) {
            // Distance insight strip for hunters
            if viewModel.localRole == .hunter, let latest = session.latestPing {
                HStack {
                    Image(systemName: "mappin.and.ellipse")
                        .foregroundStyle(JachtTheme.fugitiveOrange)
                    Text("Laatste ping #\(latest.index)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                    Spacer()
                    if let myLoc = viewModel.viewerCoordinate {
                        let dist = GeoMath.distanceMeters(from: myLoc, to: latest.coordinate)
                        let bearing = GeoMath.bearingDegrees(from: myLoc, to: latest.coordinate)
                        Text("\(GeoMath.formatDistanceDutch(dist)) • \(GeoMath.compassDirectionDutch(degrees: bearing))")
                            .font(.system(.caption, design: .monospaced).weight(.bold))
                            .foregroundStyle(JachtTheme.hunterCyan)
                    } else {
                        Text(GeoMath.formatDuration(max(0, viewModel.now.timeIntervalSince(latest.timestamp))) + " geleden")
                            .font(.caption)
                            .foregroundStyle(JachtTheme.textSecondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(JachtTheme.background.opacity(0.88))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(JachtTheme.stroke, lineWidth: 1))
            }

            HStack(spacing: 10) {
                compactAction(icon: "list.bullet", label: "Pings (\(session.pings.count))") {
                    viewModel.showPingHistorySheet = true
                }

                compactAction(icon: "book.closed", label: "Regels") {
                    viewModel.showRulesSheet = true
                }

                compactAction(icon: "location.fill", label: "Centreer") {
                    viewModel.triggerCenterMap()
                }

                if viewModel.localRole == .hunter && session.phase == .hunting {
                    Button {
                        viewModel.showCatchSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "hand.raised.fill")
                            Text("Vangst")
                        }
                        .font(.system(.subheadline, design: .rounded).weight(.black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 13)
                        .background(JachtTheme.alertRed)
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .shadow(color: JachtTheme.alertRed.opacity(0.45), radius: 8, y: 3)
                    }
                    .buttonStyle(.plain)
                } else if viewModel.localRole == .fugitive && viewModel.localPlayer?.isCaught != true && session.phase == .hunting {
                    Button {
                        viewModel.triggerManualPing()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                            Text("Ping")
                        }
                        .font(.system(.subheadline, design: .rounded).weight(.black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 13)
                        .background(JachtTheme.fugitiveOrange)
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func compactAction(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.bold))
                Text(label)
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(JachtTheme.background.opacity(0.88))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(JachtTheme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
