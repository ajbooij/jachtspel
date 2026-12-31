import SwiftUI
import JachtseizoenCore

public struct CatchVerificationSheet: View {
    @Bindable var viewModel: AppViewModel
    let session: GameSessionState
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var selectedTargetId: String?

    public init(viewModel: AppViewModel, session: GameSessionState) {
        self.viewModel = viewModel
        self.session = session
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let pending = session.pendingCatch {
                    pendingView(pending)
                } else {
                    reportView
                }
                Spacer()
            }
            .padding(20)
            .background(JachtTheme.background.ignoresSafeArea())
            .navigationTitle("Vangst")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Sluit") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }

    private var reportView: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(JachtTheme.alertRed.opacity(0.16))
                    .frame(width: 82, height: 82)
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(JachtTheme.alertRed)
            }

            Text("Vangst melden")
                .font(.system(.title2, design: .rounded).weight(.black))
                .foregroundStyle(.white)

            Text(
                session.settings.isTagOnlyCatch
                    ? "Heb je de vluchteling fysiek aangetikt? Meld de vangst voor directe bevestiging."
                    : "Heb je de vluchteling aangetikt of sta je binnen \(session.settings.catchRadiusMeters) m? Meld de vangst voor directe bevestiging."
            )
                .font(.subheadline)
                .foregroundStyle(JachtTheme.textSecondary)
                .multilineTextAlignment(.center)

            if let myLoc = viewModel.viewerCoordinate, let latest = session.latestPing {
                let dist = GeoMath.distanceMeters(from: myLoc, to: latest.coordinate)
                TacticalCard(padding: 12) {
                    HStack {
                        Text("Afstand tot laatste ping")
                            .font(.caption)
                            .foregroundStyle(JachtTheme.textSecondary)
                        Spacer()
                        Text(GeoMath.formatDistanceDutch(dist))
                            .font(.system(.subheadline, design: .monospaced).weight(.bold))
                            .foregroundStyle(JachtTheme.hunterCyan)
                    }
                }
            }

            if session.uncaughtFugitives.count > 1 {
                TacticalCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("WIE HEB JE GEPAKT?")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(JachtTheme.textMuted)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(session.uncaughtFugitives) { fug in
                                    let active = (selectedTargetId ?? session.uncaughtFugitives.first?.id) == fug.id
                                    Button {
                                        selectedTargetId = fug.id
                                    } label: {
                                        Text(fug.name)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(active ? JachtTheme.fugitiveOrange : .white)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(active ? JachtTheme.fugitiveOrange.opacity(0.22) : JachtTheme.surfaceElevated)
                                            .clipShape(Capsule())
                                            .overlay(Capsule().stroke(active ? JachtTheme.fugitiveOrange : JachtTheme.stroke, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }

            TextField("Korte notitie (optioneel), bijv. 'Bij de Dom!'", text: $note)
                .textFieldStyle(.plain)
                .padding(14)
                .background(JachtTheme.surfaceElevated)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(JachtTheme.stroke, lineWidth: 1)
                )

            Button {
                let targetId = selectedTargetId ?? session.uncaughtFugitives.first?.id
                viewModel.requestCatch(note: note, targetFugitiveId: targetId)
            } label: {
                Label("VANGST MELDEN!", systemImage: "exclamationmark.triangle.fill")
            }
            .buttonStyle(JachtPrimaryButtonStyle(color: JachtTheme.alertRed))
        }
    }

    private func pendingView(_ pending: CatchRequest) -> some View {
        let isTarget = pending.targetFugitiveId.map { $0 == viewModel.localPlayerId } ?? (viewModel.localRole == .fugitive)
        return VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(JachtTheme.alertRed.opacity(0.2))
                    .frame(width: 84, height: 84)
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(JachtTheme.alertRed)
            }

            Text(isTarget ? "Ben je gepakt?" : "Wachten op bevestiging")
                .font(.system(.title2, design: .rounded).weight(.black))
                .foregroundStyle(.white)

            TacticalCard(borderColor: JachtTheme.alertRed.opacity(0.45)) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Gemeld door")
                            .font(.caption)
                            .foregroundStyle(JachtTheme.textMuted)
                        Spacer()
                        Text(pending.hunterName)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                    }

                    if let targetName = pending.targetFugitiveName {
                        HStack {
                            Text("Vluchteling")
                                .font(.caption)
                                .foregroundStyle(JachtTheme.textMuted)
                            Spacer()
                            Text(targetName)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                        }
                    }

                    if let distance = pending.distanceMeters {
                        HStack {
                            Text("GPS-afstand")
                                .font(.caption)
                                .foregroundStyle(JachtTheme.textMuted)
                            Spacer()
                            let threshold = session.settings.isTagOnlyCatch ? 25.0 : Double(session.settings.catchRadiusMeters)
                            Text(GeoMath.formatDistanceDutch(distance))
                                .font(.system(.subheadline, design: .monospaced).weight(.bold))
                                .foregroundStyle(distance <= threshold ? JachtTheme.successGreen : JachtTheme.warningAmber)
                        }
                    }

                    if let note = pending.note, !note.isEmpty {
                        Divider().overlay(JachtTheme.stroke)
                        Text("\"\(note)\"")
                            .font(.subheadline.italic())
                            .foregroundStyle(JachtTheme.textSecondary)
                    }
                }
            }

            if isTarget {
                Button {
                    viewModel.respondCatch(accept: true)
                    dismiss()
                } label: {
                    Label("Bevestig vangst (ik ben gepakt)", systemImage: "checkmark.seal.fill")
                }
                .buttonStyle(JachtPrimaryButtonStyle(color: JachtTheme.alertRed))

                Button {
                    viewModel.respondCatch(accept: false)
                    dismiss()
                } label: {
                    Label("Niet gepakt (afwijzen)", systemImage: "xmark.circle.fill")
                }
                .buttonStyle(JachtSecondaryButtonStyle(tint: JachtTheme.hunterCyan))
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Wachten tot de vluchteling reageert...")
                        .font(.subheadline)
                        .foregroundStyle(JachtTheme.textSecondary)
                }

                if viewModel.isLocalHost {
                    Button {
                        viewModel.respondCatch(accept: true, forceByHost: true)
                        dismiss()
                    } label: {
                        Label("Forceer vangst (Spelleider)", systemImage: "crown.fill")
                    }
                    .buttonStyle(JachtPrimaryButtonStyle(color: JachtTheme.fugitiveOrange))
                }
            }
        }
    }
}
