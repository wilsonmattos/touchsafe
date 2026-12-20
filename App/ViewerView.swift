import SwiftUI
import UIKit

// The picture on the whole screen, always on dark. Pinching works, and so do two large buttons.
struct ViewerView: View {
    @Environment(AppModel.self) private var model
    @State private var picture: Decoded?
    @State private var problem: String?
    @State private var zoom = Zoom()
    let viewing: AppModel.Viewing
    private var now: UUID { model.viewing?.photo ?? viewing.photo }
    private var item: Item? { model.item(viewing.item) }
    private var photos: [PhotoInfo] { item?.pictures ?? [] }        // a file opens in Apple's viewer instead
    private func title(_ photo: PhotoInfo) -> String { item?.title(of:photo) ?? photo.side.title }
    var body: some View {
        ZStack {
            Theme.night.ignoresSafeArea()
            if let picture = picture {
                ZoomView(picture:picture,zoom:zoom)
                    .ignoresSafeArea(edges:.top)
                    .accessibilityElement()
                    .accessibilityLabel("\(photos.first { $0.id == now }.map(title) ?? "") picture")
                    .accessibilityAddTraits(.isImage)
                    .accessibilityIdentifier("picture")
            } else if let problem = problem {
                Text(problem).font(.title3).foregroundStyle(.white).multilineTextAlignment(.center).padding(32)
            } else { ProgressView().tint(.white).controlSize(.large) }
        }
        .overlay(alignment:.top) {
            HStack {
                TopButton("Close",symbol:"xmark",overPicture:true) { model.viewing = nil }
                Spacer()
                if picture != nil {
                    TopButton("Share Picture",symbol:"square.and.arrow.up",overPicture:true) { Task { await model.share(now,of:viewing.item) } }
                        .background { ShareAnchor(packet:packet) { model.sharing = nil } }
                }
            }
            .padding(.horizontal,Metrics.gap).padding(.vertical,4)
        }
        .safeAreaInset(edge:.bottom,spacing:0) { buttons }
        .environment(\.colorScheme,.dark)
        .messages(when:!model.showsCover)
        .sharing(when:!model.showsCover)
        .statusBarHidden()
        // Not when it is only covered: Control Center goes away again, and the picture should still be there.
        .onChange(of:model.isOpen) { _,open in if !open { picture = nil } }
        .task(id:"\(now) \(model.place(now) == nil)") {        // again when it has arrived
            (picture,problem) = (nil,nil)
            do {
                let next = try await Decoded.make(try await model.photo(now),longest:3000)
                if model.isOpen { picture = next; zoom.reset() }
            } catch is CancellationError {} catch { problem = model.place(now).map { "\($0.words). Nothing was deleted. It opens as soon as iCloud has brought it." } ?? "This picture did not open. Nothing was deleted. Close it and try again." }
        }
    }
    private var packet: Packet? { if case .sheet(let packet) = model.sharing { return packet } else { return nil } }
    private var buttons: some View {
        VStack(spacing:12) {
            if photos.count > 1 {
                HStack(spacing:12) {
                    ForEach(photos) { photo in
                        let chosen = photo.id == now
                        BigButton(title(photo),symbol:chosen ? "checkmark" : nil,kind:chosen ? .main : .night,tight:.word) { model.viewing?.photo = photo.id }
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
            }
            HStack(spacing:12) {
                tool("Turn","rotate.right") { zoom.turn() }
                tool("Smaller","minus.magnifyingglass") { zoom.step(1/1.8) }
                tool("Larger","plus.magnifyingglass") { zoom.step(1.8) }
            }
        }
        .column()
        .padding(.horizontal,Metrics.gap).padding(.vertical,12)
        .background(Theme.night)
    }
    private func tool(_ title: String,_ symbol: String,_ action: @escaping () -> Void) -> some View {
        Button(action:action) { Image(systemName:symbol).font(.system(size:26,weight:.semibold)) }
            .buttonStyle(BigStyle(kind:.night))
            .accessibilityLabel(title)
    }
}

// Lets the buttons reach the scroll view.
@MainActor final class Zoom {
    fileprivate weak var view: ZoomScroll?
    func step(_ by: CGFloat) { view?.step(by) }
    func reset() { view?.fit() }
    func turn() { view?.turn() }
}

private struct ZoomView: UIViewRepresentable {
    let picture: Decoded, zoom: Zoom
    func makeUIView(context: Context) -> ZoomScroll {
        let view = ZoomScroll(picture.image)
        zoom.view = view
        return view
    }
    func updateUIView(_ view: ZoomScroll,context: Context) { view.show(picture.image) }
    static func dismantleUIView(_ view: ZoomScroll,coordinator: ()) { view.show(nil) }
}

fileprivate final class ZoomScroll: UIScrollView, UIScrollViewDelegate {
    private let picture = UIImageView()
    private var turns = 0, fitted = CGSize.zero
    init(_ image: UIImage) {
        super.init(frame:.zero)
        delegate = self
        maximumZoomScale = 8
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        picture.contentMode = .scaleAspectFit
        picture.image = image
        addSubview(picture)
        let twice = UITapGestureRecognizer(target:self,action:#selector(tapped))
        twice.numberOfTapsRequired = 2
        addGestureRecognizer(twice)
    }
    required init?(coder: NSCoder) { nil }
    func show(_ image: UIImage?) { if picture.image !== image { picture.image = image; turns = 0; fit() } }
    func fit() { zoomScale = 1; fitted = .zero; setNeedsLayout() }
    func turn() {
        guard let image = picture.image?.cgImage else { return }
        turns = (turns+1) % 4
        picture.image = UIImage(cgImage:image,scale:1,orientation:[.up,.right,.down,.left][turns])
        fit()
    }
    func step(_ by: CGFloat) { setZoomScale(min(maximumZoomScale,max(1,zoomScale*by)),animated:true) }
    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        if zoomScale > 1.05 { setZoomScale(1,animated:true); return }
        let at = tap.location(in:picture), side = CGSize(width:bounds.width/3,height:bounds.height/3)
        zoom(to:CGRect(x:at.x-side.width/2,y:at.y-side.height/2,width:side.width,height:side.height),animated:true)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != fitted, let image = picture.image, bounds.width > 0, image.size.width > 0 {
            fitted = bounds.size
            zoomScale = 1
            let scale = min(bounds.width/image.size.width,bounds.height/image.size.height)
            picture.frame = CGRect(x:0,y:0,width:image.size.width*scale,height:image.size.height*scale)
            contentSize = picture.frame.size
            // Round like the card itself. A page has straight corners.
            picture.layer.cornerRadius = CardPicture.roundness(Int(image.size.width),Int(image.size.height))*max(picture.frame.width,picture.frame.height)
            picture.layer.masksToBounds = true
        }
        // In the middle while it is smaller than the screen.
        contentInset = UIEdgeInsets(top:max(0,(bounds.height-picture.frame.height)/2),left:max(0,(bounds.width-picture.frame.width)/2),bottom:0,right:0)
    }
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
}
