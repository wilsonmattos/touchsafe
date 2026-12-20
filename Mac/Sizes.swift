import Observation
import SwiftUI

// The sizes for a desk: smaller than under a finger, and still larger than usual on a Mac, because
// not every hand is steady. The shared screens ask for .body or .title3 and for Metrics, and get these.

// macOS has no text size that an app could follow, so TouchSafe has its own, in the View menu and in Settings.
@MainActor @Observable final class TextSize {
    static let now = TextSize()
    static let steps: [(title: String,by: CGFloat)] = [("Small",0.88),("Standard",1),("Large",1.16),("Larger",1.35),("Huge",1.6),("Largest",1.9)]
    private static let name = "textSize"
    private(set) var step: Int
    private init() { step = Self.possible((UserDefaults.standard.object(forKey:Self.name) as? Int ?? 0)+1) }       // nothing saved is the standard
    private static func possible(_ step: Int) -> Int { min(max(0,step),steps.count-1) }
    func set(_ to: Int) { step = Self.possible(to); UserDefaults.standard.set(step-1,forKey:Self.name) }
    var by: CGFloat { Self.steps[step].by }
    // From here on the screens put below each other what does not fit side by side.
    var kind: DynamicTypeSize { by >= 1.6 ? .accessibility1 : by >= 1.35 ? .xxLarge : .large }
}

// Read while a screen is drawn, so every screen is drawn again when the size changes.
private func sized(_ size: CGFloat,_ weight: Font.Weight = .regular) -> Font { .system(size:size*by,weight:weight) }
private var by: CGFloat { MainActor.assumeIsolated { TextSize.now.by } }
extension Font {
    static var largeTitle: Font { sized(28) }
    static var title: Font { sized(24) }
    static var title2: Font { sized(20) }
    static var title3: Font { sized(17) }
    static var headline: Font { sized(15,.semibold) }
    static var body: Font { sized(15) }
    static var callout: Font { sized(14) }
    static var subheadline: Font { sized(13) }
    static var caption: Font { sized(12) }
    static func system(_ style: TextStyle,design: Design? = nil,weight: Weight? = nil) -> Font {
        let size: CGFloat = switch style { case .largeTitle: 28; case .title: 24; case .title2: 20; case .title3: 17; case .headline, .body: 15; case .callout: 14; case .subheadline: 13; default: 12 }
        return .system(size:size*by,weight:weight,design:design)
    }
}

enum Metrics {
    static var row: CGFloat { 62*min(by,1.3) }      // smallest height of an item in the list
    static var button: CGFloat { 44*min(by,1.3) }   // smallest height of a main button
    static var target: CGFloat { 40*min(by,1.3) }   // smallest side of anything that can be clicked
    static let gap: CGFloat = 16
    static let corner: CGFloat = 16
    static let column: CGFloat = 620
}

// In Settings. Every size is shown as large as it will be.
struct TextSizeChoice: View {
    var body: some View {
        Text("Text").sectionTitle()
        HStack(spacing:8) {
            ForEach(TextSize.steps.indices,id:\.self) { step in
                let chosen = TextSize.now.step == step
                Button { TextSize.now.set(step) } label: { Text("A").font(.system(size:14*TextSize.steps[step].by,weight:.semibold)) }
                    .buttonStyle(BigStyle(kind:chosen ? .main : .plain))
                    .accessibilityLabel("\(TextSize.steps[step].title) text").accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(16).slab()
    }
}
