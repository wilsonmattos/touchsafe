import SwiftUI

extension View {
    // The questions before the share sheet. Only the view in front shows them.
    func sharing(when front: Bool) -> some View { modifier(ShareQuestions(front:front)) }
}

private struct ShareQuestions: ViewModifier {
    @Environment(AppModel.self) private var model
    let front: Bool
    func body(content: Content) -> some View {
        content.overlay {
            if front, case .which(let id) = model.sharing, let item = model.item(id) {
                Panel(title:item.files.isEmpty ? "Share which picture?" : "Share which one?",text:item.shownTitle) {
                    VStack(spacing:10) {
                        ForEach(item.photos.filter { !$0.newer }) { photo in BigButton(item.title(of:photo),symbol:photo.file?.kind.symbol ?? "photo") { Task { await model.share(photo.id,of:id) } } }
                        BigButton("Cancel",kind:.plain) { model.sharing = nil }
                    }
                }
            }
            if front, case .tell(let id,let photo) = model.sharing {
                let what = model.item(id)?.photos.first { $0.id == photo }?.file == nil ? "picture" : "file"
                Panel(title:"The \(what) leaves TouchSafe",text:"The app or person you choose gets a copy to keep. TouchSafe cannot take it back or cover it there.") {
                    BigButton("Cancel",kind:.plain) { model.sharing = nil }
                    BigButton("Share",symbol:"square.and.arrow.up") { Task { await model.shareAfterWord() } }
                }
            }
        }
    }
}
