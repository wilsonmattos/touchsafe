import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// The system's panels on a page: a file to choose, a place for a file, a picture from Photos. A page opens one with
// `show`, and what it answers comes in here alone, through SystemPanel.answer (Core/AppModel.swift). A lock closes it.
extension View {
    func choosesFile(_ panel: Binding<SystemPanel>,_ types: [UTType],_ use: @escaping (Result<URL,Error>) -> Void) -> some View {
        modifier(Panels(panel:panel,kind:.file(types,use)))
    }
    func movesFile(_ panel: Binding<SystemPanel>,_ file: URL?,_ use: @escaping (Result<URL,Error>) -> Void) -> some View {
        modifier(Panels(panel:panel,kind:.move(file,use)))
    }
    func choosesPhoto(_ panel: Binding<SystemPanel>,_ use: @escaping (PhotosPickerItem) -> Void) -> some View {
        modifier(Panels(panel:panel,kind:.photo(use)))
    }
}

private enum PanelKind { case file([UTType],(Result<URL,Error>) -> Void), move(URL?,(Result<URL,Error>) -> Void), photo((PhotosPickerItem) -> Void) }

private struct Panels: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var panel: SystemPanel
    let kind: PanelKind
    func body(content: Content) -> some View {
        content
            .background { if panel.number > 0 { OnePanel(asked:panel,open:$panel.open,kind:kind).id(panel.number) } }
            .onChange(of:model.isOpen) { _,open in if !open { panel.open = false } }
    }
}

// One opening of a panel. Every opening is a view of its own that keeps what it was asked with, so an answer that comes late
// speaks for its own panel and never for the one that is open by then. It stays until the next opening: the system closes a
// panel first and answers after that.
private struct OnePanel: View {
    @Environment(AppModel.self) private var model
    let asked: SystemPanel
    @Binding var open: Bool
    let kind: PanelKind
    @State private var shown = false
    @State private var photo: PhotosPickerItem?
    var body: some View {
        panel.accessibilityHidden(true)
            .onAppear { shown = open }
            .onChange(of:open) { _,now in if !now { shown = false } }
            .onChange(of:shown) { _,now in if !now { open = false } }
    }
    @ViewBuilder private var panel: some View {
        #if TESTING
        // A test never opens one. It gets the way of the answer, as the system would.
        Color.clear.onChange(of:shown) { _,now in
            guard now else { return }
            switch kind {
            case .file, .move: StandInPanels.files.append(chosen)
            case .photo: StandInPanels.photos.append { photo = $0; picked($0) }
            }
        }
        #else
        switch kind {
        case .file(let types,_): Color.clear.fileImporter(isPresented:$shown,allowedContentTypes:types) { chosen($0) }
        case .move(let file,_): Color.clear.fileMover(isPresented:$shown,file:file) { chosen($0) }
        case .photo:
            Color.clear.photosPicker(isPresented:$shown,selection:$photo,matching:.images)
                .onChange(of:photo) { _,item in if let item { photo = nil; picked(item) } }
        }
        #endif
    }
    private func chosen(_ answer: Result<URL,Error>) {
        switch kind { case .file(_,let use), .move(_,let use): asked.answer(model) { use(answer) }; case .photo: break }
    }
    private func picked(_ item: PhotosPickerItem) { if case .photo(let use) = kind { asked.answer(model) { use(item) } } }
}

#if TESTING
@MainActor enum StandInPanels { static var files: [(Result<URL,Error>) -> Void] = [], photos: [(PhotosPickerItem) -> Void] = [] }
#endif
