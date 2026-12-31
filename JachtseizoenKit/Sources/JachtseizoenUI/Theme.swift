import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

public enum JachtTheme {
    public static let background = Color(hex: 0x0D0F14)
    public static let surface = Color(hex: 0x171B24)
    public static let surfaceElevated = Color(hex: 0x1F2532)
    public static let stroke = Color.white.opacity(0.09)

    public static let fugitiveOrange = Color(hex: 0xFF5A1F)
    public static let hunterCyan = Color(hex: 0x00D4FF)
    public static let alertRed = Color(hex: 0xFF2D55)
    public static let successGreen = Color(hex: 0x30D158)
    public static let warningAmber = Color(hex: 0xFFD60A)
    public static let textPrimary = Color.white
    public static let textSecondary = Color.white.opacity(0.68)
    public static let textMuted = Color.white.opacity(0.45)

    public static func copyToClipboard(_ value: String) {
        #if os(iOS)
        UIPasteboard.general.string = value
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        #endif
    }
}

public extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

public struct TacticalCard<Content: View>: View {
    private let padding: CGFloat
    private let borderColor: Color
    private let content: Content

    public init(
        padding: CGFloat = 16,
        borderColor: Color = JachtTheme.stroke,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.borderColor = borderColor
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .background(JachtTheme.surface.opacity(0.95))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            )
    }
}

public struct JachtPrimaryButtonStyle: ButtonStyle {
    public let color: Color

    public init(color: Color = JachtTheme.fugitiveOrange) {
        self.color = color
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .padding(.horizontal, 18)
            .background(
                LinearGradient(
                    colors: [color, color.opacity(0.82)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: color.opacity(configuration.isPressed ? 0.15 : 0.35), radius: 10, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

public struct JachtSecondaryButtonStyle: ButtonStyle {
    public let tint: Color

    public init(tint: Color = .white) {
        self.tint = tint
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .padding(.horizontal, 14)
            .background(JachtTheme.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(tint.opacity(0.28), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

public struct RoleBadge: View {
    public let text: String
    public let color: Color
    public var systemImage: String? = nil

    public init(text: String, color: Color, systemImage: String? = nil) {
        self.text = text
        self.color = color
        self.systemImage = systemImage
    }

    public var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.bold))
            }
            Text(text)
                .font(.caption2.weight(.black))
                .tracking(0.8)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.16))
        .clipShape(Capsule())
        .overlay(
            Capsule().stroke(color.opacity(0.35), lineWidth: 1)
        )
    }
}
