import SwiftUI
import MapKit
import JachtseizoenCore

public struct TacticalMapView: View {
    let session: GameSessionState
    let localPlayerId: String?
    let fugitiveLiveLocation: Coordinate?
    let now: Date
    let selectedPing: PingRecord?
    let centerTrigger: Int
    var showsSearchRadius: Bool = true
    var interactive: Bool = true

    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 52.0907, longitude: 5.1214),
            span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)
        )
    )
    @State private var hasCenteredInitially = false
    @State private var pulse = false

    public init(
        session: GameSessionState,
        localPlayerId: String?,
        fugitiveLiveLocation: Coordinate?,
        now: Date,
        selectedPing: PingRecord? = nil,
        centerTrigger: Int = 0,
        showsSearchRadius: Bool = true,
        interactive: Bool = true
    ) {
        self.session = session
        self.localPlayerId = localPlayerId
        self.fugitiveLiveLocation = fugitiveLiveLocation
        self.now = now
        self.selectedPing = selectedPing
        self.centerTrigger = centerTrigger
        self.showsSearchRadius = showsSearchRadius
        self.interactive = interactive
    }

    private var localRole: PlayerRole {
        session.players.first(where: { $0.id == localPlayerId })?.role ?? .hunter
    }

    private func fugitiveColor(for playerId: String?) -> Color {
        let palette: [Color] = [
            JachtTheme.fugitiveOrange,
            Color(hex: 0xBF5AF2),
            JachtTheme.warningAmber,
            JachtTheme.successGreen,
            JachtTheme.alertRed,
            JachtTheme.hunterCyan
        ]
        guard let playerId,
              let idx = session.fugitives.firstIndex(where: { $0.id == playerId }) else {
            return JachtTheme.fugitiveOrange
        }
        return palette[idx % palette.count]
    }

    private var groupedPings: [(key: String, pings: [PingRecord])] {
        let dict = Dictionary(grouping: session.pings, by: { $0.playerId ?? "default" })
        return dict.keys.sorted().map { key in
            (key: key, pings: (dict[key] ?? []).sorted { $0.timestamp < $1.timestamp })
        }
    }

    public var body: some View {
        Map(position: $cameraPosition, interactionModes: interactive ? .all : []) {
            ForEach(groupedPings, id: \.key) { group in
                let color = group.key == "default" ? JachtTheme.fugitiveOrange : fugitiveColor(for: group.key)
                let latest = group.pings.last
                let fugPlayer = group.key == "default" ? nil : session.players.first(where: { $0.id == group.key })

                if group.pings.count >= 2 {
                    MapPolyline(coordinates: group.pings.map { $0.coordinate.clLocationCoordinate })
                        .stroke(
                            color.opacity(0.82),
                            style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round, dash: [8, 6])
                        )
                }

                if showsSearchRadius, let latest, session.phase == .hunting, fugPlayer?.isCaught != true {
                    MapCircle(
                        center: latest.coordinate.clLocationCoordinate,
                        radius: session.searchRadiusMeters(for: latest, at: now)
                    )
                    .foregroundStyle(color.opacity(0.14))
                    .stroke(color.opacity(0.6), lineWidth: 1.5)
                }

                ForEach(group.pings) { ping in
                    let isLatest = ping.id == latest?.id
                    let label = (isLatest && session.fugitives.count > 1) ? ping.playerName : nil
                    Annotation("Ping #\(ping.index)", coordinate: ping.coordinate.clLocationCoordinate) {
                        PingMarkerView(index: ping.index, isLatest: isLatest, pulse: pulse, color: color, label: label)
                    }
                }
            }

            // Visible hunters
            ForEach(session.hunters) { hunter in
                if let loc = hunter.lastLocation {
                    Annotation(hunter.name, coordinate: loc.clLocationCoordinate) {
                        HunterMarkerView(
                            name: hunter.id == localPlayerId ? "Jij" : hunter.name,
                            isSelf: hunter.id == localPlayerId
                        )
                    }
                }
            }

            // Fugitive's own live marker (ONLY visible to the fugitive themselves!)
            if localRole == .fugitive,
               let live = fugitiveLiveLocation ?? session.players.first(where: { $0.id == localPlayerId })?.lastLocation {
                Annotation("Jij (Vluchteling)", coordinate: live.clLocationCoordinate) {
                    FugitiveSelfMarkerView(pulse: pulse)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .onAppear {
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                pulse = true
            }
            if !hasCenteredInitially {
                centerOnBestCoordinate(animated: false)
                hasCenteredInitially = true
            }
        }
        .onChange(of: selectedPing?.id) { _, _ in
            if let selectedPing {
                withAnimation(.easeInOut(duration: 0.5)) {
                    cameraPosition = .region(
                        MKCoordinateRegion(
                            center: selectedPing.coordinate.clLocationCoordinate,
                            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
                        )
                    )
                }
            }
        }
        .onChange(of: centerTrigger) { _, _ in
            centerOnBestCoordinate(animated: true)
        }
        .onChange(of: session.pings.count) { oldCount, newCount in
            if newCount > oldCount && oldCount == 0 {
                centerOnBestCoordinate(animated: true)
            }
        }
    }

    private func centerOnBestCoordinate(animated: Bool) {
        let region: MKCoordinateRegion
        if session.phase == .finished && session.pings.count >= 2 {
            let lats = session.pings.map { $0.coordinate.latitude }
            let lons = session.pings.map { $0.coordinate.longitude }
            let center = CLLocationCoordinate2D(
                latitude: ((lats.min() ?? 52.09) + (lats.max() ?? 52.09)) / 2,
                longitude: ((lons.min() ?? 5.12) + (lons.max() ?? 5.12)) / 2
            )
            let latSpan = max(0.01, ((lats.max() ?? 52.09) - (lats.min() ?? 52.09)) * 1.65)
            let lonSpan = max(0.01, ((lons.max() ?? 5.12) - (lons.min() ?? 5.12)) * 1.65)
            region = MKCoordinateRegion(
                center: center,
                span: MKCoordinateSpan(latitudeDelta: latSpan, longitudeDelta: lonSpan)
            )
        } else if localRole == .fugitive,
                  let live = fugitiveLiveLocation ?? session.players.first(where: { $0.id == localPlayerId })?.lastLocation {
            region = MKCoordinateRegion(
                center: live.clLocationCoordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.016, longitudeDelta: 0.016)
            )
        } else if let latest = session.latestPing {
            region = MKCoordinateRegion(
                center: latest.coordinate.clLocationCoordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)
            )
        } else if let selfHunter = session.hunters.first(where: { $0.id == localPlayerId })?.lastLocation {
            region = MKCoordinateRegion(
                center: selfHunter.clLocationCoordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)
            )
        } else {
            region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 52.0907, longitude: 5.1214),
                span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)
            )
        }

        if animated {
            withAnimation(.easeInOut(duration: 0.55)) {
                cameraPosition = .region(region)
            }
        } else {
            cameraPosition = .region(region)
        }
    }
}

private struct PingMarkerView: View {
    let index: Int
    let isLatest: Bool
    let pulse: Bool
    var color: Color = JachtTheme.fugitiveOrange
    var label: String? = nil

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                if isLatest {
                    Circle()
                        .fill(color.opacity(0.32))
                        .frame(width: 48, height: 48)
                        .scaleEffect(pulse ? 1.28 : 0.88)
                        .opacity(pulse ? 0.35 : 0.85)
                }
                Circle()
                    .fill(isLatest ? color : JachtTheme.surfaceElevated)
                    .frame(width: isLatest ? 30 : 24, height: isLatest ? 30 : 24)
                    .overlay(
                        Circle().stroke(isLatest ? .white : color, lineWidth: isLatest ? 2.5 : 1.5)
                    )
                    .shadow(color: color.opacity(isLatest ? 0.7 : 0.25), radius: 6)

                Text("\(index)")
                    .font(.system(size: isLatest ? 12 : 10, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
            if let label, !label.isEmpty {
                Text(label)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(JachtTheme.background.opacity(0.86))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(color, lineWidth: 1))
            }
        }
    }
}

private struct HunterMarkerView: View {
    let name: String
    let isSelf: Bool

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Circle()
                    .fill(JachtTheme.hunterCyan)
                    .frame(width: isSelf ? 26 : 22, height: isSelf ? 26 : 22)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .shadow(color: JachtTheme.hunterCyan.opacity(0.7), radius: 6)
                Image(systemName: "scope")
                    .font(.system(size: isSelf ? 12 : 10, weight: .bold))
                    .foregroundStyle(.black)
            }
            Text(name)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(JachtTheme.background.opacity(0.82))
                .clipShape(Capsule())
        }
    }
}

private struct FugitiveSelfMarkerView: View {
    let pulse: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(JachtTheme.fugitiveOrange.opacity(0.28))
                .frame(width: 44, height: 44)
                .scaleEffect(pulse ? 1.2 : 0.9)
            Circle()
                .fill(JachtTheme.fugitiveOrange)
                .frame(width: 28, height: 28)
                .overlay(Circle().stroke(.white, lineWidth: 2.5))
                .shadow(color: JachtTheme.fugitiveOrange.opacity(0.75), radius: 8)
            Image(systemName: "figure.run")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}
