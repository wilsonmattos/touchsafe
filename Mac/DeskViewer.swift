import AppKit
import SwiftUI

// A picture in the whole window, always on dark. Pinching, two clicks and the buttons make it larger.
struct DeskViewer: View {
    @Environment(AppModel.self) private var model
    @State private var picture: Decoded?
    @State private var problem: String?
    @State private var zoom = DeskZoom()
    let viewing: AppModel.Viewing
    private var photos: [PhotoInfo] { model.item(viewing.item)?.pictures ?? [] }        // a file opens in Apple's viewer instead
    private func title(_ photo: PhotoInfo) -> String { model.item(viewing.item)?.title(of:photo) ?? photo.side.title }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                TopButton("Close",symbol:"xmark",words:"Close",overPicture:true) { model.viewing = nil }
                Spacer()
                if photos.count > 1 {
                    ForEach(photos) { photo in
                        let chosen = photo.id == viewing.photo
                        BigButton(title(photo),symbol:chosen ? "checkmark" : nil,kind:chosen ? .main : .night) { model.viewing?.photo = photo.id }
                            .frame(width:130*TextSize.now.by).accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                    Spacer()
                }
                TopButton("Share Picture",symbol:"square.and.arrow.up",words:"Share",overPicture:true) { Task { await model.share(viewing.photo,of:viewing.item) } }
                    .disabled(picture == nil)
            }
            .padding(.leading,84).padding(.trailing,16).padding(.vertical,10)
            Group {
                if let picture = picture {
                    ZoomBoard(picture:picture,zoom:zoom).accessibilityElement().accessibilityLabel("\(photos.first { $0.id == viewing.photo }.map(title) ?? "") picture").accessibilityAddTraits(.isImage)
                } else if let problem = problem { Text(problem).font(.title3).foregroundStyle(.white).multilineTextAlignment(.center).padding(32) }
                else { ProgressView().controlSize(.large) }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            HStack(spacing:12) {
                tool("Turn","rotate.right") { zoom.turn() }
                tool("Smaller","minus.magnifyingglass") { zoom.step(1/1.6) }
                tool("Larger","plus.magnifyingglass") { zoom.step(1.6) }
            }
            .padding(.vertical,12)
        }
        .background(Theme.night)
        .environment(\.colorScheme,.dark)
        .onChange(of:model.isOpen) { _,open in if !open { picture = nil } }
        .task(id:viewing.photo) {
            (picture,problem) = (nil,nil)
            do {
                let next = try await Decoded.make(try await model.photo(viewing.photo),longest:3000)
                if model.isOpen { picture = next }
            } catch is CancellationError {} catch { problem = "This picture did not open. Nothing was deleted. Close it and try again." }
        }
    }
    private func tool(_ title: String,_ symbol: String,_ action: @escaping () -> Void) -> some View {
        BigButton(title,symbol:symbol,kind:.night,action:action).frame(width:130*TextSize.now.by)
    }
}

// Lets the buttons reach the scroll view.
@MainActor final class DeskZoom {
    fileprivate weak var view: ZoomScroll?
    func step(_ by: CGFloat) { view?.step(by) }
    func turn() { view?.turn() }
}
private struct ZoomBoard: NSViewRepresentable {
    let picture: Decoded, zoom: DeskZoom
    func makeNSView(context: Context) -> ZoomScroll {
        let view = ZoomScroll(frame:.zero)
        zoom.view = view
        view.show(picture.image)
        return view
    }
    func updateNSView(_ view: ZoomScroll,context: Context) { view.show(picture.image) }
    static func dismantleNSView(_ view: ZoomScroll,coordinator: ()) { view.show(nil) }
}
private final class ZoomScroll: NSScrollView {
    private final class Middle: NSClipView {        // in the middle while it is smaller than the window
        override func constrainBoundsRect(_ wanted: NSRect) -> NSRect {
            var to = super.constrainBoundsRect(wanted)
            guard let inside = documentView?.frame else { return to }
            if inside.width < to.width { to.origin.x = (inside.width-to.width)/2 }
            if inside.height < to.height { to.origin.y = (inside.height-to.height)/2 }
            return to
        }
    }
    private let picture = NSImageView()
    private var shown: NSImage?, turns = 0, fitted = CGSize.zero
    override init(frame: NSRect) {
        super.init(frame:frame)
        let middle = Middle()
        middle.drawsBackground = false
        contentView = middle
        drawsBackground = false
        hasVerticalScroller = true; hasHorizontalScroller = true; autohidesScrollers = true; scrollerStyle = .overlay
        allowsMagnification = true
        picture.imageScaling = .scaleAxesIndependently
        documentView = picture
        let twice = NSClickGestureRecognizer(target:self,action:#selector(clicked))
        twice.numberOfClicksRequired = 2
        addGestureRecognizer(twice)
    }
    required init?(coder: NSCoder) { nil }
    func show(_ image: NSImage?) {
        guard shown !== image else { return }
        shown = image; turns = 0
        draw()
    }
    func turn() { turns = (turns+1) % 4; draw() }
    private func draw() {
        picture.image = turns == 0 ? shown : shown?.cgImage.map { NSImage(cgImage:$0,scale:1,orientation:[.up,.right,.down,.left][turns]) }
        fitted = .zero; needsLayout = true
    }
    private var whole: CGFloat {
        guard let size = picture.image?.size, size.width > 0, size.height > 0, bounds.width > 60, bounds.height > 20 else { return 1 }
        return min((bounds.width-40)/size.width,(bounds.height-8)/size.height)
    }
    override func layout() {
        super.layout()
        guard bounds.size != fitted, let size = picture.image?.size, bounds.width > 0 else { return }
        fitted = bounds.size
        picture.frame = NSRect(origin:.zero,size:size)
        minMagnification = whole; maxMagnification = max(whole*8,1)
        magnification = whole
    }
    func step(_ by: CGFloat) { animator().setMagnification(min(maxMagnification,max(minMagnification,magnification*by)),centeredAt:CGPoint(x:documentVisibleRect.midX,y:documentVisibleRect.midY)) }
    @objc private func clicked(_ click: NSClickGestureRecognizer) {
        let at = click.location(in:picture)
        animator().setMagnification(magnification > whole*1.05 ? whole : whole*3,centeredAt:at)
    }
}
