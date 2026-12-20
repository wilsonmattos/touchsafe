import SwiftUI

// Turning and cutting. The corners are as large as a thumb, and a picture that is
// right as it is needs one touch.
struct CutView: View {
    @Environment(AppModel.self) private var model
    @State private var picture: Decoded?
    @State private var held: CGRect?            // the frame when a finger came down
    let form: CardForm
    private var edit: PictureEdit { form.cutting?.edit ?? PictureEdit() }
    private var side: Binding<Side> { Binding(get:{ form.cutting?.side ?? .front },set:{ form.cutting?.side = $0 }) }
    private static let grip: CGFloat = 60
    var body: some View {
        VStack(spacing:0) {
            GeometryReader { space in
                if let picture = picture { board(picture,space.size) } else { ProgressView().controlSize(.large).frame(maxWidth:.infinity,maxHeight:.infinity) }
            }
            .padding(.vertical,8)
            VStack(spacing:12) {
                if let problem = form.problem { ProblemLabel(problem) }
                HStack(spacing:12) {
                    BigButton("Left",symbol:"rotate.left",kind:.plain,tight:.symbol) { form.cutting?.edit.turn(right:false) }.accessibilityLabel("Turn left")
                    BigButton("Right",symbol:"rotate.right",kind:.plain,tight:.symbol) { form.cutting?.edit.turn(right:true) }.accessibilityLabel("Turn right")
                    BigButton("All",symbol:"arrow.up.left.and.arrow.down.right",kind:.plain,tight:.symbol) { form.cutting?.edit.useWhole() }.accessibilityLabel("Use the whole picture")
                }
                if form.item.kind != .passport, form.item.kind != .note { SideChoice(side:side) }
                if form.cutting?.taken != nil {
                    let old = form.cutting?.asTaken == true
                    BigButton(old ? "Back to the Clean Picture" : "As It Was Taken",symbol:old ? "wand.and.rays" : "arrow.uturn.backward",kind:.plain) { form.cutting?.swap() }.disabled(form.busy)
                }
            }
            .padding(.horizontal,Metrics.gap).padding(.bottom,12)
            .column()
            BottomBar(fades:false) {
                BigButton("Cancel",kind:.plain) { form.cutting = nil }.disabled(form.busy)
                BigButton("Use Picture",symbol:"checkmark",busy:form.reading) { Task { await model.finishCutting(form) } }
            }
        }
        .paper()
        .messages(when:!model.showsCover)
        // Again after every unlock. The frame and the turns are in the form.
        .task(id:[model.isOpen,form.cutting?.asTaken == true]) {
            picture = nil
            guard model.isOpen, let data = form.cutting?.data else { return }
            picture = try? await Decoded.make(data,longest:2000)
        }
    }
    private func board(_ picture: Decoded,_ space: CGSize) -> some View {
        let image = turned(picture.image)
        let room = CGSize(width:space.width-Self.grip,height:space.height-Self.grip)
        let scale = min(room.width/image.size.width,room.height/image.size.height)
        let size = CGSize(width:image.size.width*scale,height:image.size.height*scale), crop = edit.crop
        let frame = CGRect(x:crop.minX*size.width,y:crop.minY*size.height,width:crop.width*size.width,height:crop.height*size.height)
        return ZStack(alignment:.topLeading) {
            Image(uiImage:image).resizable().frame(width:size.width,height:size.height).accessibilityHidden(true)
            // Dark around what stays.
            Path { $0.addRect(CGRect(origin:.zero,size:size)); $0.addRect(frame) }.fill(Color.black.opacity(0.55),style:FillStyle(eoFill:true)).allowsHitTesting(false)
            Rectangle().fill(Color.white.opacity(0.001)).overlay(Rectangle().strokeBorder(.white,lineWidth:3))
                .frame(width:frame.width,height:frame.height).offset(x:frame.minX,y:frame.minY)
                .gesture(drag { start,by in form.cutting?.edit.slide(to:CGPoint(x:start.minX+by.width/size.width,y:start.minY+by.height/size.height)) })
                .accessibilityHidden(true)
            ForEach(PictureEdit.Corner.allCases,id:\.self) { corner in
                let at = corner.point(in:frame)
                Circle().fill(Theme.fill).overlay(Circle().strokeBorder(.white,lineWidth:3)).frame(width:34,height:34)
                    .frame(width:Self.grip,height:Self.grip).contentShape(Circle())
                    .offset(x:at.x-Self.grip/2,y:at.y-Self.grip/2)
                    .gesture(drag { start,by in
                        let from = corner.point(in:start)
                        form.cutting?.edit.move(corner,to:CGPoint(x:from.x+by.width/size.width,y:from.y+by.height/size.height))
                    })
                    .accessibilityElement().accessibilityLabel("\(corner.title) corner").accessibilityIdentifier("\(corner)")
                    .accessibilityAdjustableAction { way in nudge(corner,way == .increment ? 0.05 : -0.05) }
            }
        }
        .frame(width:size.width,height:size.height)
        .position(x:space.width/2,y:space.height/2)
    }
    private func turned(_ image: UIImage) -> UIImage {
        guard edit.turns > 0, let plain = image.cgImage else { return image }
        return UIImage(cgImage:plain,scale:1,orientation:[.up,.right,.down,.left][edit.turns])
    }
    // Measured from where the frame was when the finger came down, so it never runs ahead.
    private func drag(_ move: @escaping (CGRect,CGSize) -> Void) -> some Gesture {
        DragGesture(minimumDistance:1,coordinateSpace:.global)
            .onChanged { way in
                let start = held ?? edit.crop
                held = start
                move(start,way.translation)
            }
            .onEnded { _ in held = nil }
    }
    // For VoiceOver: a step outward or inward.
    private func nudge(_ corner: PictureEdit.Corner,_ by: CGFloat) {
        let at = corner.point(in:edit.crop), left = corner == .topLeft || corner == .bottomLeft, top = corner == .topLeft || corner == .topRight
        form.cutting?.edit.move(corner,to:CGPoint(x:at.x+(left ? -by : by),y:at.y+(top ? -by : by)))
    }
}

private extension PictureEdit.Corner {
    var title: String {
        switch self { case .topLeft: return "Top left"; case .topRight: return "Top right"; case .bottomLeft: return "Bottom left"; case .bottomRight: return "Bottom right" }
    }
    func point(in r: CGRect) -> CGPoint {
        CGPoint(x:self == .topLeft || self == .bottomLeft ? r.minX : r.maxX,y:self == .topLeft || self == .topRight ? r.minY : r.maxY)
    }
}
