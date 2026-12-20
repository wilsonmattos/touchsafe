import SwiftUI
import UniformTypeIdentifiers

// The system's own paste button, which is why iOS asks no question. SwiftUI's
// PasteButton is the same control but always small, so this one sets the size.
struct BigPasteButton: View {
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo:.headline) private var height: CGFloat = Metrics.button
    private let types: [UTType], paste: ([NSItemProvider]) -> Void
    init(_ types: [UTType],paste: @escaping ([NSItemProvider]) -> Void) { self.types = types; self.paste = paste }
    var body: some View {
        // The colors of a plain button. They cannot be see-through: iOS ignores a paste button it calls hard to read.
        PasteControl(types:types.map(\.identifier),paste:paste)
            .id(scheme)         // its colors are fixed once it is made
            .frame(maxWidth:.infinity)
            .frame(height:min(max(Metrics.button,height),110))
    }
}

private struct PasteControl: UIViewRepresentable {
    let types: [String], paste: ([NSItemProvider]) -> Void
    func makeUIView(context: Context) -> Holder { Holder(self,UITraitCollection(userInterfaceStyle:context.environment.colorScheme == .dark ? .dark : .light)) }
    func updateUIView(_ view: Holder,context: Context) { view.paste = paste }
    final class Holder: UIView {
        var paste: ([NSItemProvider]) -> Void
        init(_ look: PasteControl,_ traits: UITraitCollection) {
            paste = look.paste
            super.init(frame:.zero)
            pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers:look.types)
            let style = UIPasteControl.Configuration()
            style.displayMode = .iconAndLabel
            style.cornerStyle = .fixed
            style.cornerRadius = Metrics.button/2
            style.baseForegroundColor = Theme.accentUI.resolvedColor(with:traits)
            style.baseBackgroundColor = Theme.quietUI.resolvedColor(with:traits)
            let control = UIPasteControl(configuration:style)
            control.target = self
            control.frame = bounds
            control.autoresizingMask = [.flexibleWidth,.flexibleHeight]
            addSubview(control)
        }
        required init?(coder: NSCoder) { nil }
        override func paste(itemProviders: [NSItemProvider]) { paste(itemProviders) }
    }
}
