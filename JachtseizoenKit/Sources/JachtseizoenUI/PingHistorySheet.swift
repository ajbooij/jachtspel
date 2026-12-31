import SwiftUI
import JachtseizoenCore

public struct PingHistorySheet: View {
    @Bindable var viewModel: AppViewModel
    let session: GameSessionState
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = 0

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    public init(viewModel: AppViewModel, session: GameSessionState) {
        self.viewModel = viewModel
        self.session = session
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Weergave", selection: $selectedTab) {
                    Text("GPS-Pings (\(session.pings.count))").tag(0)
                    Text("Logboek (\(session.events.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if selectedTab == 0 {
                    pingsList
                } else {
                    eventsList
                }
            }
            .background(JachtTheme.background.ignoresSafeArea())
            .navigationTitle("Ping-historie")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sluit") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var pingsList: some View {
        Group {
            if session.pings.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.largeTitle)
                        .foregroundStyle(JachtTheme.textMuted)
                    Text("Nog geen GPS-pings ontvangen")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("De eerste ping verschijnt zodra de voorsprong is afgelopen.")
                        .font(.caption)
                        .foregroundStyle(JachtTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(session.pings.reversed()) { ping in
                            Button {
                                viewModel.focusPingOnMap(ping)
                                dismiss()
                            } label: {
                                TacticalCard(
                                    padding: 13,
                                    borderColor: ping.id == session.latestPing?.id
                                        ? JachtTheme.fugitiveOrange.opacity(0.6)
                                        : JachtTheme.stroke
                                ) {
                                    HStack(spacing: 12) {
                                        ZStack {
                                            Circle()
                                                .fill(ping.id == session.latestPing?.id ? JachtTheme.fugitiveOrange : JachtTheme.surfaceElevated)
                                                .frame(width: 36, height: 36)
                                            Text("#\(ping.index)")
                                                .font(.caption.weight(.black))
                                                .foregroundStyle(.white)
                                        }

                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(Self.timeFormatter.string(from: ping.timestamp))
                                                    .font(.system(.subheadline, design: .monospaced).weight(.bold))
                                                    .foregroundStyle(.white)
                                                if session.fugitives.count > 1, let pName = ping.playerName {
                                                    RoleBadge(text: pName, color: JachtTheme.fugitiveOrange)
                                                }
                                                if ping.isManual {
                                                    RoleBadge(text: "HANDMATIG", color: JachtTheme.hunterCyan)
                                                }
                                            }
                                            Text("\(GeoMath.formatDuration(max(0, viewModel.now.timeIntervalSince(ping.timestamp)))) geleden")
                                                .font(.caption)
                                                .foregroundStyle(JachtTheme.textSecondary)
                                        }

                                        Spacer()

                                        if let myLoc = viewModel.viewerCoordinate {
                                            let dist = GeoMath.distanceMeters(from: myLoc, to: ping.coordinate)
                                            let dir = GeoMath.compassDirectionDutch(
                                                degrees: GeoMath.bearingDegrees(from: myLoc, to: ping.coordinate)
                                            )
                                            VStack(alignment: .trailing, spacing: 2) {
                                                Text(GeoMath.formatDistanceDutch(dist))
                                                    .font(.system(.subheadline, design: .monospaced).weight(.bold))
                                                    .foregroundStyle(JachtTheme.hunterCyan)
                                                Text("Richting \(dir)")
                                                    .font(.caption2)
                                                    .foregroundStyle(JachtTheme.textMuted)
                                            }
                                        } else {
                                            Image(systemName: "arrow.up.right.square")
                                                .foregroundStyle(JachtTheme.textMuted)
                                        }
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
            }
        }
    }

    private var eventsList: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(session.events.reversed()) { event in
                    HStack(alignment: .top, spacing: 10) {
                        Text(Self.timeFormatter.string(from: event.timestamp))
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(JachtTheme.textMuted)
                        Text(event.message)
                            .font(.caption)
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(12)
                    .background(JachtTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
    }
}
