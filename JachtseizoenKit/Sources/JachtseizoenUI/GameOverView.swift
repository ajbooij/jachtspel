import SwiftUI
import JachtseizoenCore

public struct GameOverView: View {
    @Bindable var viewModel: AppViewModel
    let session: GameSessionState

    public init(viewModel: AppViewModel, session: GameSessionState) {
        self.viewModel = viewModel
        self.session = session
    }

    private var accentColor: Color {
        switch session.winner {
        case .hunters: return JachtTheme.hunterCyan
        case .fugitive: return JachtTheme.fugitiveOrange
        case nil, .some(GameWinner.none): return JachtTheme.textSecondary
        }
    }

    private var headline: String {
        let multi = session.fugitives.count > 1
        switch session.endReason {
        case .caught: return multi ? "ALLE VLUCHTELINGEN ZIJN GEPAKT!" : "DE VLUCHTELING IS GEPAKT!"
        case .timeExpired: return multi ? "DE VLUCHTELINGEN ZIJN ONTSNAPT!" : "DE VLUCHTELING IS ONTSNAPT!"
        case .cancelled, .none: return "SPEL BEËINDIGD"
        }
    }

    private var subtitle: String {
        switch session.endReason {
        case .caught: return "Team Jagers heeft de klopjacht gewonnen."
        case .timeExpired: return "De tijd is om — knap uit handen gebleven!"
        case .cancelled, .none: return "De spelleider heeft deze ronde gestopt."
        }
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(accentColor.opacity(0.18))
                            .frame(width: 86, height: 86)
                        Image(systemName: session.endReason == .caught ? "checkmark.seal.fill" : (session.endReason == .timeExpired ? "trophy.fill" : "flag.checkered"))
                            .font(.system(size: 40, weight: .bold))
                            .foregroundStyle(accentColor)
                    }

                    Text(headline)
                        .font(.system(size: 24, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)

                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(JachtTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 16)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    statCard(title: "WINNAAR", value: session.winner?.displayName ?? "-", color: accentColor)
                    statCard(title: "SPEELTIJD", value: GeoMath.formatDuration(session.elapsedDuration(at: viewModel.now)), color: .white)
                    statCard(title: "GPS-PINGS", value: "\(session.pings.count)", color: JachtTheme.fugitiveOrange)
                    statCard(title: "ROUTE-AFSTAND", value: GeoMath.formatDistanceDutch(session.totalFugitivePingDistanceMeters), color: JachtTheme.hunterCyan)
                }

                TacticalCard(padding: 0, borderColor: accentColor.opacity(0.35)) {
                    TacticalMapView(
                        session: session,
                        localPlayerId: viewModel.localPlayerId,
                        fugitiveLiveLocation: nil,
                        now: viewModel.now,
                        showsSearchRadius: false,
                        interactive: true
                    )
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                }

                VStack(spacing: 10) {
                    if viewModel.isSimulationMode {
                        Button {
                            let role = viewModel.localRole
                            let preset = session.settings.preset ?? .demoSneltest
                            Task { await viewModel.startSimulation(asRole: role, preset: preset) }
                        } label: {
                            Label("Nieuwe simulatie starten", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(JachtPrimaryButtonStyle(color: accentColor))
                    }

                    Button {
                        Task { await viewModel.leaveSession() }
                    } label: {
                        Label("Terug naar startscherm", systemImage: "house.fill")
                    }
                    .buttonStyle(JachtSecondaryButtonStyle(tint: .white))
                }
                .padding(.bottom, 20)
            }
            .padding(.horizontal, 18)
        }
        .background(JachtTheme.background.ignoresSafeArea())
    }

    private func statCard(title: String, value: String, color: Color) -> some View {
        TacticalCard(padding: 14) {
            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(JachtTheme.textMuted)
                    .tracking(0.8)
                Text(value)
                    .font(.system(.title3, design: .rounded).weight(.black))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
