import SwiftUI
import TallyKit

/// THE APP'S ONE POPOVER (his ask, 2026-10-11: "make sure all app's popovers use
/// same component"). A small panel floating ABOVE the control that opened it,
/// on the thin material. A tap anywhere outside it closes it.
///
/// DRAWN ONCE, AT THE ROOT. Two earlier versions failed:
///
/// - SwiftUI's `.popover` took two presses to open and showed two of itself:
///   the control it hangs from re-renders when it lights up, and the popover
///   was presented again mid-animation.
/// - An `.overlay` on the control could not float clear of it reliably and
///   knew nothing of the screen's edges: the battery's panel, wider than the
///   battery and centred on it near the left edge, ran off the screen.
///
/// So the control only reports where it is (in the root's coordinate space) and
/// hands its panel to `FloatingCenter`; `FloatingHost`, over the whole app,
/// measures the panel and places it above the control, kept inside the screen.
@MainActor
final class FloatingCenter: ObservableObject {
    struct Shown {
        let id: UUID
        let anchor: CGRect
        let lift: CGFloat
        let panel: AnyView
        let close: () -> Void
        /// Places a tap goes THROUGH the outside-tap layer rather than closing
        /// the panel (the plates: `-` and `+` change the weight under it).
        var passThrough: [CGRect] = []
    }
    @Published var shown: Shown?

    func dismiss() {
        let close = shown?.close
        shown = nil
        close?()
    }
}

/// The coordinate space every floating anchor is read in.
enum FloatingSpace { static let name = "floating-root" }

struct FloatingHost: ViewModifier {
    @StateObject private var center = FloatingCenter()
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .environmentObject(center)
            .coordinateSpace(name: FloatingSpace.name)
            .overlay {
                if let shown = center.shown {
                    GeometryReader { geo in
                        ZStack(alignment: .topLeading) {
                            // TAP OUTSIDE CLOSES. Nearly clear, so it takes the touch.
                            Color.black.opacity(0.001)
                                .contentShape(Holes(holes: shown.passThrough), eoFill: true)
                                .onTapGesture { center.dismiss() }
                            shown.panel
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: S.corner)
                                    .fill(.ultraThinMaterial))
                                .fixedSize()
                                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                                .offset(place(shown, in: geo.size))
                                .opacity(size == .zero ? 0 : 1)
                        }
                    }
                    .transition(.opacity)
                    .id(shown.id)
                }
            }
            .animation(.easeOut(duration: 0.15), value: center.shown?.id)
    }

    /// Centred over the control, `lift` above its top, kept 12pt inside the
    /// screen's sides; below the control only if there is no room above.
    private func place(_ s: FloatingCenter.Shown, in screen: CGSize) -> CGSize {
        let margin: CGFloat = 12
        var x = s.anchor.midX - size.width / 2
        x = min(max(x, margin), max(margin, screen.width - margin - size.width))
        var y = s.anchor.minY - s.lift - size.height
        if y < margin { y = s.anchor.maxY + s.lift }
        return CGSize(width: x, height: y)
    }
}

/// On a control: report where it is, and while `shown` is true put `panel` up.
struct Floating<Panel: View>: ViewModifier {
    @EnvironmentObject private var center: FloatingCenter
    @Binding var shown: Bool
    var lift: CGFloat
    var passThrough: [CGRect] = []
    @ViewBuilder let panel: () -> Panel
    @State private var frame: CGRect = .zero
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(FloatingSpace.name))
            } action: { frame = $0 }
            .onChange(of: shown) { _, now in
                if now {
                    center.shown = .init(id: id, anchor: frame, lift: lift,
                                         panel: AnyView(panel()),
                                         close: { shown = false },
                                         passThrough: passThrough)
                } else if center.shown?.id == id {
                    center.shown = nil
                }
            }
    }
}

extension View {
    func floating<Panel: View>(_ shown: Binding<Bool>, lift: CGFloat = 14,
                               passThrough: [CGRect] = [],
                               @ViewBuilder panel: @escaping () -> Panel) -> some View {
        modifier(Floating(shown: shown, lift: lift, passThrough: passThrough, panel: panel))
    }

    /// Once, at the root: where every `floating` panel is drawn.
    func floatingHost() -> some View { modifier(FloatingHost()) }
}

/// The outside-tap layer's shape: the whole screen with holes cut in it,
/// filled even-odd, so a tap in a hole reaches what is underneath.
private struct Holes: Shape {
    let holes: [CGRect]
    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        for hole in holes { path.addRect(hole) }
        return path
    }
}

