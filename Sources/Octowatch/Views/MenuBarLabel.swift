import SwiftUI

struct MenuBarLabel: View {
    let status: AggregateStatus
    @MainActor private static var icons: [AggregateStatus: NSImage] = [:]

    var body: some View {
        Image(nsImage: renderIcon())
    }

    @MainActor
    private func renderIcon() -> NSImage {
        if let icon = Self.icons[status] { return icon }
        let content = Image(systemName: status.iconName)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(status.bubbleColor)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 2.0

        guard let cgImage = renderer.cgImage else {
            return NSImage(systemSymbolName: "circle.dashed", accessibilityDescription: nil)
                ?? NSImage()
        }

        let nsImage = NSImage(
            cgImage: cgImage,
            size: NSSize(
                width: CGFloat(cgImage.width) / 2.0,
                height: CGFloat(cgImage.height) / 2.0
            )
        )
        nsImage.isTemplate = false
        Self.icons[status] = nsImage
        return nsImage
    }
}

extension AggregateStatus {
    var bubbleColor: Color {
        switch self {
        case .idle: return .gray
        case .allGreen: return .green
        case .inProgress: return .orange
        case .failed: return .red
        case .unavailable: return .secondary
        }
    }
}
