import PhotosUI
import SwiftUI

// The pictures of the form as tiles. Each tile says which side it shows, and the whole tile is the
// target: what can be done with a picture opens from it, so the form itself stays quiet.
// A side that is still missing is an empty tile that starts the camera.
struct FormPictures: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let form: CardForm
    @Binding var picked: UUID?                  // the tile whose choices are open
    @Binding var chosen: PhotosPickerItem?
    let file: () -> Void, paste: ([NSItemProvider]) -> Void, quiet: () -> Void       // quiet: the keyboard goes away
    @State private var adding = false
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            // A new card starts here, so its ways in are in view. Later they wait behind Add Picture.
            if form.shots.isEmpty {
                VStack(alignment:.leading,spacing:12) { ScanButtons(form:form).simultaneousGesture(TapGesture().onEnded(quiet)); sources }.padding(16).slab()
            } else {
                // Not lazy: so few are always all there, for VoiceOver as well.
                let tiles = form.shots.map(Tile.shot)+form.missingSteps.map(Tile.missing), across = size.isAccessibilitySize ? 1 : 2
                VStack(spacing:12) {
                    ForEach(Array(stride(from:0,to:tiles.count,by:across)),id:\.self) { start in
                        HStack(alignment:.top,spacing:12) {
                            ForEach(tiles[start..<min(start+across,tiles.count)]) { tile($0).frame(maxWidth:.infinity) }
                            if tiles.count-start < across { Color.clear.frame(maxWidth:.infinity,maxHeight:0) }
                        }
                    }
                }
                .simultaneousGesture(TapGesture().onEnded(quiet))      // not over Paste: the system button would lose its touch
                more
            }
            if form.reading && form.cutting == nil {
                HStack(spacing:12) { ProgressView(); Text("Reading the picture") }.font(.title3).frame(minHeight:Metrics.target).padding(.horizontal,16)
            }
        }
    }
    private enum Tile: Identifiable {
        case shot(CardForm.Shot), missing(ScanStep)
        var id: String { switch self { case .shot(let shot): return shot.id.uuidString; case .missing(let step): return step.side.rawValue } }
    }
    @ViewBuilder private func tile(_ tile: Tile) -> some View {
        switch tile {
        case .shot(let shot): if shot.isPicture { ShotTile(form:form,shot:shot) { picked = shot.id } } else { FileTile(form:form,shot:shot) { picked = shot.id } }
        case .missing(let step): EmptyTile(form:form,step:step)
        }
    }
    private var more: some View {
        VStack(alignment:.leading,spacing:0) {
            Button { withAnimation(.easeOut(duration:0.2)) { adding.toggle() } } label: {
                HStack(spacing:12) {
                    Image(systemName:"plus.circle.fill").font(.title2)
                    Text("Add Picture or File").font(.title3.weight(.semibold))
                    Spacer(minLength:0)
                    Image(systemName:"chevron.down").font(.body.weight(.semibold)).rotationEffect(.degrees(adding ? 180 : 0))
                }
                .foregroundStyle(Theme.accent)
                .padding(.horizontal,16)
                .frame(maxWidth:.infinity,minHeight:Metrics.button,alignment:.leading)
            }
            .buttonStyle(RowStyle())
            .accessibilityValue(adding ? "Open" : "")
            if adding { VStack(alignment:.leading,spacing:12) { ScanButtons(form:form); sources }.padding([.horizontal,.bottom],16).transition(.opacity) }
        }
        .slab()
    }
    private var sources: some View {
        VStack(alignment:.leading,spacing:12) {
            // Pages of paper for any kind, as one PDF file. A kind made of pages already offers it above.
            if !form.item.kind.scanSteps.contains(where:\.pages) {
                BigButton("Scan Pages",symbol:"doc.viewfinder",kind:.plain) { model.scanPages(form) }.disabled(form.busy)
            }
            let layout = size >= .xxLarge ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:8))
            layout {
                PhotosPicker(selection:$chosen,matching:.images) { SourceLabel("Photos","photo.on.rectangle") }
                    .buttonStyle(BigStyle(kind:.plain)).accessibilityLabel("Choose from Photos")
                Button(action:file) { SourceLabel("Files","folder") }
                    .buttonStyle(BigStyle(kind:.plain)).accessibilityLabel("Choose from Files")
                BigPasteButton([.image,.data],paste:paste)
            }
            .disabled(form.busy)
            Text("Files can be of any kind, up to 50 MB each. A picture from Photos also stays there.").font(.subheadline).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true)
        }
    }
}

struct SourceLabel: View {
    let title: String, symbol: String
    init(_ title: String,_ symbol: String) { self.title = title; self.symbol = symbol }
    var body: some View { HStack(spacing:8) { Image(systemName:symbol); Text(title).lineLimit(1).minimumScaleFactor(0.7) }.font(.headline) }
}

// One picture: itself, its side and whether it is saved. A removed one comes back with one touch.
private struct ShotTile: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let form: CardForm, shot: CardForm.Shot, open: () -> Void
    var body: some View {
        let title = form.item.kind.title(of:shot.side)
        // A veiled one, of a Social Security card, asks Face ID or Touch ID first: what can be done with it shows it whole.
        Button { if shot.removed { keep() } else if form.unveils { open() } else { Task { if await model.confirm(Ask.show(.ssn)) { open() } } } } label: {
            VStack(alignment:.leading,spacing:10) {
                Color.clear.aspectRatio(CardShape.ratio,contentMode:.fit)
                    .overlay { Picture(shot,longest:form.unveils ? Previews.row*2 : Previews.veiled) { Likeness(form.item,shot.side == .back ? .back : .front).lying(0.5) }.veiled(!form.unveils) }
                    .opacity(shot.removed ? 0.35 : 1)
                HStack(spacing:8) {
                    VStack(alignment:.leading,spacing:2) {
                        Text(title).font(.headline).foregroundStyle(Theme.ink)
                        Text(shot.removed ? "Goes when you save" : shot.isSaved ? "Saved" : "New").font(.subheadline).foregroundStyle(Theme.soft)
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                    Image(systemName:shot.removed ? "arrow.uturn.backward" : "ellipsis")
                        .font(.body.weight(.bold)).foregroundStyle(Theme.accent)
                        .frame(width:size.isAccessibilitySize ? 52 : 36,height:size.isAccessibilitySize ? 52 : 36).background(Theme.quiet,in:Circle())
                }
            }
            .padding(10)
            .background(Theme.raised,in:RoundedRectangle(cornerRadius:20,style:.continuous))
            .contentShape(RoundedRectangle(cornerRadius:20,style:.continuous))
        }
        .buttonStyle(TileStyle())
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(shot.removed ? "Keep Picture" : "\(title) picture")
        .accessibilityValue(shot.removed ? "\(title), goes when you save" : shot.isSaved ? "Saved" : "New")
        .accessibilityHint(shot.removed ? "" : form.unveils ? "Side, take again or remove" : "After \(model.unlockName): side, take again or remove")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(shot.removed ? "removed picture" : "form picture")
    }
    private func keep() { if let i = form.shots.firstIndex(where:{ $0.id == shot.id }) { form.shots[i].removed = false } }
}

// A file in the same place and shape as a picture: its sign, its name and its size. Removing it waits behind the tile,
// as for a picture. One of a kind that only a newer TouchSafe knows stays as it is.
private struct FileTile: View {
    @Environment(\.dynamicTypeSize) private var size
    let form: CardForm, shot: CardForm.Shot, open: () -> Void
    private func keep() { if let i = form.shots.firstIndex(where:{ $0.id == shot.id }) { form.shots[i].removed = false } }
    var body: some View {
        let file = shot.file, kind = file?.kind ?? (words:"Update to open it",symbol:"questionmark.square.dashed"), name = file?.name ?? "Made by a newer TouchSafe"
        Button { if shot.removed { keep() } else if !shot.isNewer { open() } } label: {
            VStack(alignment:.leading,spacing:10) {
                Color.clear.aspectRatio(CardShape.ratio,contentMode:.fit)
                    .overlay { FileSign(symbol:kind.symbol,words:kind.words) }
                    .opacity(shot.removed ? 0.35 : 1)
                HStack(spacing:8) {
                    VStack(alignment:.leading,spacing:2) {
                        Text(name).font(.headline).foregroundStyle(Theme.ink).lineLimit(2).truncationMode(.middle)
                        Text(shot.removed ? "Goes when you save" : [shot.isSaved ? "Saved" : "New",file?.sizeWords].compactMap { $0 }.joined(separator:", "))
                            .font(.subheadline).foregroundStyle(Theme.soft)
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                    if !shot.isNewer {
                        Image(systemName:shot.removed ? "arrow.uturn.backward" : "ellipsis")
                            .font(.body.weight(.bold)).foregroundStyle(Theme.accent)
                            .frame(width:size.isAccessibilitySize ? 52 : 36,height:size.isAccessibilitySize ? 52 : 36).background(Theme.quiet,in:Circle())
                    }
                }
            }
            .padding(10)
            .background(Theme.raised,in:RoundedRectangle(cornerRadius:20,style:.continuous))
            .contentShape(RoundedRectangle(cornerRadius:20,style:.continuous))
        }
        .buttonStyle(TileStyle())
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(shot.removed ? "Keep File" : "File \(name)")
        .accessibilityValue(shot.removed ? "\(name), goes when you save" : [kind.words,file?.sizeWords,shot.isSaved ? "Saved" : "New"].compactMap { $0 }.joined(separator:", "))
        .accessibilityHint(shot.removed || shot.isNewer ? "" : "Remove")
        .accessibilityAddTraits(shot.isNewer ? [] : .isButton)
        .accessibilityIdentifier(shot.removed ? "removed file" : "form file")
    }
}

// A side the camera has not been given yet.
private struct EmptyTile: View {
    @Environment(AppModel.self) private var model
    let form: CardForm, step: ScanStep
    var body: some View {
        Button { model.scan(form,again:step.side) } label: {
            VStack(alignment:.leading,spacing:10) {
                Color.clear.aspectRatio(CardShape.ratio,contentMode:.fit)
                    .overlay {
                        VStack(spacing:6) {
                            Image(systemName:"camera.viewfinder").font(.title)
                            Text(step.scan).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(Theme.accent).padding(6)
                    }
                VStack(alignment:.leading,spacing:2) {
                    Text(form.item.kind.title(of:step.side)).font(.headline).foregroundStyle(Theme.ink)
                    Text("Not added yet").font(.subheadline).foregroundStyle(Theme.soft)
                }
                .frame(minHeight:36)
            }
            .padding(10)
            .frame(maxWidth:.infinity,alignment:.leading)
            .overlay { RoundedRectangle(cornerRadius:20,style:.continuous).strokeBorder(Theme.accent.opacity(0.55),style:StrokeStyle(lineWidth:2,dash:[7,6])) }
            .contentShape(RoundedRectangle(cornerRadius:20,style:.continuous))
        }
        .buttonStyle(TileStyle())
        .disabled(form.saving)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(step.scan)
        .accessibilityAddTraits(.isButton)
    }
}

private struct TileStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(!enabled ? 0.45 : configuration.isPressed ? 0.7 : 1).hoverEffect(.highlight)
    }
}

enum CardShape { static let ratio: CGFloat = 85.6/53.98 }

// What can be done with one picture, over the form and in reach of the thumb.
// Removing waits here, away from the form, so no stray touch takes a picture away.
struct ShotChoices: View {
    @Environment(AppModel.self) private var model
    let form: CardForm, id: UUID, close: () -> Void
    var body: some View {
        if let shot = form.shots.first(where:{ $0.id == id }), let file = shot.file {
            // A file has no side and nothing to cut.
            Panel(title:file.name,text:shot.isSaved ? "Saved with this \(form.item.kind.long.lowercased()), \(file.sizeWords)." : "New, \(file.sizeWords). It is kept when you save.") {
                VStack(spacing:10) {
                    BigButton("Remove File",symbol:"xmark",kind:.plain) {
                        close()
                        if shot.isSaved { if let i = form.shots.firstIndex(where:{ $0.id == id }) { form.shots[i].removed = true } }
                        else { form.shots.removeAll { $0.id == id } }
                    }
                    BigButton("Done") { close() }
                }
            }
        } else if let shot = form.shots.first(where:{ $0.id == id }), shot.isPicture {
            let kind = form.item.kind
            Panel(title:"\(kind.title(of:shot.side)) picture",text:shot.isSaved ? "Saved with this \(kind.thing)." : "New. It is kept when you save.") {
                VStack(spacing:10) {
                    // A passport has one page that counts, and a note has no sides.
                    if kind != .passport, kind != .note {
                        SideChoice(side:Binding(get:{ form.shots.first { $0.id == id }?.side ?? shot.side },
                                                set:{ side in if let i = form.shots.firstIndex(where:{ $0.id == id }) { form.shots[i].side = side } }))
                    }
                    if let step = kind.scanSteps.first(where:{ $0.side == shot.side }) {
                        BigButton(step.again,symbol:"camera",kind:.plain) { close(); model.scan(form,again:step.side) }
                    }
                    if case .new(let clean) = shot.source {
                        BigButton("Turn or Cut",symbol:"crop",kind:.plain) { close(); Task { await model.cut(clean.jpeg,into:form,replacing:shot) } }
                    }
                    BigButton("Remove Picture",symbol:"xmark",kind:.plain) {
                        close()
                        if shot.isSaved { if let i = form.shots.firstIndex(where:{ $0.id == id }) { form.shots[i].removed = true } }
                        else { form.shots.removeAll { $0.id == id } }
                    }
                    BigButton("Done") { close() }
                }
            }
        }
    }
}
