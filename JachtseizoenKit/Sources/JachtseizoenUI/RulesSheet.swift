import SwiftUI
import JachtseizoenCore

public struct RulesSheet: View {
    let settings: GameSettings
    @Environment(\.dismiss) private var dismiss

    public init(settings: GameSettings) {
        self.settings = settings
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    TacticalCard(borderColor: JachtTheme.fugitiveOrange.opacity(0.4)) {
                        HStack(spacing: 12) {
                            summaryPill(title: "SPEELTIJD", value: GeoMath.formatDuration(TimeInterval(settings.gameDurationSeconds)))
                            summaryPill(title: "VOORSPRONG", value: GeoMath.formatDuration(TimeInterval(settings.headStartSeconds)))
                            summaryPill(title: "PING", value: GeoMath.formatDuration(TimeInterval(settings.pingIntervalSeconds)))
                        }
                    }

                    ForEach(RulesCatalog.sections(for: settings)) { section in
                        TacticalCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 10) {
                                    Image(systemName: section.systemImage)
                                        .font(.headline)
                                        .foregroundStyle(JachtTheme.fugitiveOrange)
                                        .frame(width: 28)
                                    Text(section.title)
                                        .font(.system(.headline, design: .rounded).weight(.bold))
                                        .foregroundStyle(.white)
                                }

                                Text(section.summary)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(JachtTheme.textSecondary)

                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(section.bullets, id: \.self) { bullet in
                                        HStack(alignment: .top, spacing: 8) {
                                            Circle()
                                                .fill(JachtTheme.hunterCyan)
                                                .frame(width: 5, height: 5)
                                                .padding(.top, 6)
                                            Text(bullet)
                                                .font(.caption)
                                                .foregroundStyle(JachtTheme.textSecondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(JachtTheme.background.ignoresSafeArea())
            .navigationTitle("Spelregels")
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

    private func summaryPill(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(JachtTheme.textMuted)
                .tracking(0.8)
            Text(value)
                .font(.system(.subheadline, design: .monospaced).weight(.black))
                .foregroundStyle(JachtTheme.fugitiveOrange)
        }
        .frame(maxWidth: .infinity)
    }
}
