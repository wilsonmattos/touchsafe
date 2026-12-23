import AppKit
import SwiftUI
import UniformTypeIdentifiers

// A picture of an item on its way out: the system's share menu, from memory. TouchSafe writes no file for it unless somebody
// chooses Save as a File…. Nothing is drawn here. What leaves is an ordinary, unprotected copy, which the question before says.
struct ShareWays: View {
    @Environment(AppModel.self) private var model
    @Environment(Desk.self) private var desk
    let packet: Packet
    var body: some View {
        Color.clear.frame(width:0,height:0).accessibilityHidden(true)
            .opensMenu { if model.sharing == .sheet(packet) { model.sharing = nil; desk.share(packet) } }          // the menu has the picture now
    }
}

// The page that a picture is shared from: another one, something in front of it, or an item or picture that iCloud took away
// ends it.
struct SharedPage: Equatable {
    let path: [UUID], viewing: AppModel.Viewing?, people: PeopleDesk.Page?, pictures: [UUID]?, covered: Bool
    @MainActor init(_ model: AppModel) {
        (path,viewing,people) = (model.path,model.viewing,model.people.page)
        let id = model.viewing?.item ?? model.path.last
        pictures = model.items.first { $0.id == id }?.photos.map(\.id)          // nil: not in the list anymore, or never was
        covered = model.settings || model.opensFile || model.form != nil || model.desk.page != nil
    }
}

extension Desk {
    static let saveItem = "Save as a File\u{2026}"
    // Copy reaches nearby devices and is gone from the clipboard after 30 seconds, like a copied number.
    func share(_ packet: Packet) {
        picture = ObjectIdentifier(packet)
        SendOut.open({ [packet.provider(while:$0,in:QuietPicture())] },of:ObjectIdentifier(packet),named:packet.name,ways:[
            SendOut.Way(title:"Copy",symbol:"doc.on.doc") { [model] end in model.copyPicture(packet.jpeg); end(.closed) },
            SendOut.Way(title:Self.saveItem,symbol:"folder") { [weak self] end in self?.saveFile(packet); end(.closed) }],in:self) { _ in }
    }
    // Nobody is given it anymore who has not been chosen yet. A sending that has begun goes on.
    func pictureLeft() {
        guard let key = picture else { return }
        picture = nil
        SendOut.drop(key) {}
    }
    func saveFile(_ packet: Packet) {
        ask {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.jpeg]
            panel.nameFieldStringValue = packet.name+".jpg"
            panel.message = "The file is not locked. Anyone who can open it sees the picture."
            return panel
        } answered: { [weak self] place in
            if let place { self?.copy({ [jpeg = packet.jpeg] in jpeg },to:place) }
        }
    }
}
