import SwiftUI

// A saved picture, small, whole and in its true shape. Until it is there, and when it cannot be read,
// the drawing stands in. VoiceOver hears from the row or the button which picture it is, never what is on it.
struct Picture<Drawing: View>: View {
    @Environment(AppModel.self) private var model
    private let id: UUID?, longest: Int, shot: CardForm.Shot?, drawing: Drawing, loaded: () -> Void
    @State private var image: Decoded?
    init(_ photo: PhotoInfo?,_ longest: Int,@ViewBuilder _ drawing: () -> Drawing,loaded: @escaping () -> Void = {}) {
        id = photo?.id; self.longest = longest; shot = nil; self.drawing = drawing(); self.loaded = loaded
    }
    // In the form, also one that is not saved yet.
    init(_ shot: CardForm.Shot?,longest: Int = Previews.row,@ViewBuilder _ drawing: () -> Drawing) {
        id = shot?.id; self.longest = longest; self.shot = shot; self.drawing = drawing(); loaded = {}
    }
    private struct Wanted: Equatable { let id: UUID?, longest: Int, open: Bool, here: Bool }
    var body: some View {
        Group {
            if id != nil, let picture = image?.image {
                Image(uiImage:picture).resizable().interpolation(.high).aspectRatio(contentMode:.fit)
                    .clipShape(PictureShape(round:CardPicture.roundness(Int(picture.size.width*picture.scale),Int(picture.size.height*picture.scale))))
            } else { drawing }
        }
        .accessibilityHidden(true)
        .onAppear { take(id.flatMap { model.preview($0,longest) }) }
        // Again for another picture, after every unlock, and when it has arrived from another device. At a lock it goes.
        .task(id:Wanted(id:id,longest:longest,open:model.isOpen,here:id.map { model.place($0) == nil } ?? true)) {
            guard let id = id, model.isOpen else { image = nil; return }
            if let there = model.preview(id,longest) { take(there); return }
            image = nil
            take(await model.loadPreview(id,longest,of:shot))
        }
    }
    private func take(_ found: CGImage?) {
        guard let found = found, model.isOpen else { return }
        image = Decoded(cut:found); loaded()
    }
}

// Corners as round as those of a card, whatever its size. Outside of them there is nothing.
struct PictureShape: Shape {
    let round: CGFloat
    func path(in rect: CGRect) -> Path {
        let r = round*max(rect.width,rect.height)
        return r > 0 ? Path(roundedRect:rect,cornerRadius:r,style:.circular) : Path(rect)
    }
}
