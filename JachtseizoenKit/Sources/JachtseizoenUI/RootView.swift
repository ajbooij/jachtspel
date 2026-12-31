import SwiftUI
import JachtseizoenCore

public struct RootView: View {
    @State private var viewModel: AppViewModel

    public init(viewModel: AppViewModel = AppViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        ZStack(alignment: .top) {
            JachtTheme.background.ignoresSafeArea()

            Group {
                if let session = viewModel.session {
                    switch session.phase {
                    case .lobby:
                        LobbyView(viewModel: viewModel, session: session)
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    case .headStart, .hunting:
                        ActiveGameView(viewModel: viewModel, session: session)
                            .transition(.opacity)
                    case .finished:
                        GameOverView(viewModel: viewModel, session: session)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                } else {
                    HomeView(viewModel: viewModel)
                        .transition(.opacity)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.86), value: viewModel.session?.phase)

            if let banner = viewModel.activeBanner {
                AlertBannerView(alert: banner) {
                    viewModel.activeBanner = nil
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(50)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $viewModel.showRulesSheet) {
            RulesSheet(settings: viewModel.session?.settings ?? .stukTVDefault)
        }
        .sheet(isPresented: $viewModel.showCatchSheet) {
            if let session = viewModel.session {
                CatchVerificationSheet(viewModel: viewModel, session: session)
            }
        }
        .sheet(isPresented: $viewModel.showPingHistorySheet) {
            if let session = viewModel.session {
                PingHistorySheet(viewModel: viewModel, session: session)
            }
        }
        .alert("Melding", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.dismissError() } }
        )) {
            Button("OK", role: .cancel) { viewModel.dismissError() }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }
}

private struct AlertBannerView: View {
    let alert: GameAlert
    let onDismiss: () -> Void

    private var accent: Color {
        switch alert.severity {
        case .info: return JachtTheme.hunterCyan
        case .warning: return JachtTheme.fugitiveOrange
        case .urgent: return JachtTheme.alertRed
        case .success: return JachtTheme.successGreen
        }
    }

    private var iconName: String {
        switch alert.severity {
        case .info: return "info.circle.fill"
        case .warning: return "dot.radiowaves.left.and.right"
        case .urgent: return "exclamationmark.triangle.fill"
        case .success: return "checkmark.seal.fill"
        }
    }

    var body: some View {
        Button(action: onDismiss) {
            HStack(spacing: 12) {
                Image(systemName: iconName)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(accent)

                VStack(alignment: .leading, spacing: 2) {
                    Text(alert.title)
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .foregroundStyle(.white)
                    Text(alert.body)
                        .font(.caption)
                        .foregroundStyle(JachtTheme.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(JachtTheme.surfaceElevated.opacity(0.98))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(accent.opacity(0.6), lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
    }
}
