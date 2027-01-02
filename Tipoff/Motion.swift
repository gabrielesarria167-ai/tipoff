import SwiftUI

/// How everything clickable answers the pointer: it grows a little under it and sinks when pressed. With Reduce Motion only the tint is left.
struct Lively: ButtonStyle {
    var tint = Color.clear, grow = 1.04
    func makeBody(configuration: Configuration) -> some View { Face(label: configuration.label, pressed: configuration.isPressed, tint: tint, grow: grow) }

    private struct Face<Label: View>: View {
        let label: Label, pressed: Bool, tint: Color, grow: CGFloat
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var still
        var body: some View {
            label
                .background(Capsule().fill(tint.opacity(over && enabled ? 0.14 : 0)))
                .scaleEffect(still || !enabled ? 1 : pressed ? 0.94 : over ? grow : 1)
                .opacity(enabled ? 1 : 0.35)
                .animation(.easeOut(duration: 0.16), value: over).animation(.easeOut(duration: 0.1), value: pressed)
                .onHover { over = $0 }
        }
    }
}

/// Tints a table row under the pointer, so it is easy to read across.
private struct RowHover: ViewModifier {
    let tint: Color
    @State private var over = false
    func body(content: Content) -> some View {
        content.pill(tint.opacity(over ? 0.1 : 0)).contentShape(.rect).onHover { over = $0 }.animation(.easeOut(duration: 0.12), value: over)
    }
}
extension View {
    func rowHover(_ tint: Color) -> some View { modifier(RowHover(tint: tint)) }
    /// A rounded band behind a table row, a little wider than its text.
    func pill(_ color: Color) -> some View { background(Capsule().fill(color).padding(.horizontal, -12)) }
}
