import SwiftUI
import UniformTypeIdentifiers

// Export and import, as pages of the settings. What they do is in Core/BackupModel.swift.

// The two ways in, as a group of the settings
struct BackupRows: View {
    @Environment(AppModel.self) private var model
    let signs: CGFloat
    var body: some View {
        Text("Backup").sectionTitle()
        VStack(spacing:0) {
            row("Export","One encrypted file with everything","square.and.arrow.up") { model.openExport() }
            Hairline().padding(.leading,30+signs)
            row("Import","From a file you exported","square.and.arrow.down") { model.openImport() }
        }
        .slab()
    }
    private func row(_ title: String,_ words: String,_ symbol: String,_ action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:14) {
                Image(systemName:symbol).font(.title3.weight(.medium)).foregroundStyle(Theme.accent).frame(width:signs)
                VStack(alignment:.leading,spacing:2) {
                    Text(title).font(.title3).foregroundStyle(Theme.ink)
                    Text(words).font(.body).foregroundStyle(Theme.soft).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                }
                .frame(maxWidth:.infinity,alignment:.leading)
                Image(systemName:"chevron.right").font(.body.weight(.semibold)).foregroundStyle(Theme.faint).accessibilityHidden(true)
            }
            .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.row)
        }
        .buttonStyle(RowStyle())
        .accessibilityLabel(title).accessibilityHint(words)
    }
}

struct BackupView: View {
    private enum Spot { case one, two }
    @Environment(AppModel.self) private var model
    @FocusState private var spot: Spot?
    @State private var choosing = false
    @State private var moving = false
    let page: BackupDesk.Page
    var body: some View {
        let desk = model.backup
        ScrollViewReader { pages in
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                switch desk.stage {
                case .asking: if page == .export { askingExport } else { askingImport }
                case .fetching: title("Import"); working("Getting the file")
                case .working: title(page == .export ? "Export" : "Import"); working(page == .export ? "Making the file and checking it" : "Checking the file and bringing it in")
                case .ready(let report): ready(report)
                case .stored(let report): stored(report)
                case .brought(let brought,let titles): self.brought(brought,titles)
                }
                if let problem = desk.problem { ProblemLabel(problem).accessibilityIdentifier("problem").id("problem") }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,Metrics.gap).padding(.top,24).padding(.bottom,32)
            .column()
        }
        .scrollDismissesKeyboard(.interactively)
        .paper()
        .safeAreaInset(edge:.bottom,spacing:0) { BottomBar { buttons } }
        .fileMover(isPresented:$moving,file:desk.file) { model.exportMoved($0) }
        .fileImporter(isPresented:$choosing,allowedContentTypes:[.data]) { answer in Task { await model.chooseImport(answer) } }
        .onChange(of:desk.problem) { _,problem in
            guard let problem else { return }
            AccessibilityNotification.Announcement(problem).post()
            withAnimation { pages.scrollTo("problem",anchor:.bottom) }      // large letters would leave it below the edge
        }
        .onChange(of:desk.stage) { spot = nil; if !model.isOpen { (choosing,moving) = (false,false) } }
        // A file panel that is open is a step at work: no click-away closes the page under it (AppModel.stepRuns).
        .onChange(of:choosing || moving) { _,open in desk.picking = open }
        // A phone that goes to sleep in the middle would lock the app and end the work.
        .onChange(of:desk.isWorking,initial:true) { _,working in UIApplication.shared.isIdleTimerDisabled = working }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; desk.picking = false }
        }
    }
    @ViewBuilder private var buttons: some View {
        let desk = model.backup
        switch desk.stage {
        case .asking where page == .export:
            BigButton("Cancel",kind:.plain) { model.closeBackup() }.padKey(.cancelAction,when:desk.password.isEmpty && desk.again.isEmpty)
            BigButton("Export",symbol:"lock.doc") { make() }
        case .asking:
            BigButton("Cancel",kind:.plain) { model.closeBackup() }.padKey(.cancelAction,when:desk.password.isEmpty)
            if desk.source == nil { BigButton("Choose File",symbol:"folder") { desk.problem = nil; choosing = true } }
            else { BigButton("Import",symbol:"square.and.arrow.down") { bring() } }
        case .fetching, .working: BigButton("Cancel",kind:.plain) { model.closeBackup() }
        case .ready:
            BigButton("Cancel",kind:.plain) { model.closeBackup() }
            BigButton("Save the File",symbol:"folder") { desk.problem = nil; moving = true }
        case .stored, .brought: BigButton("Done") { model.closeBackup() }.padKey(.cancelAction)
        }
    }
    private func make() { spot = nil; Task { await model.makeExport() } }
    private func bring() { spot = nil; Task { await model.runImport() } }

    // Export
    @ViewBuilder private var askingExport: some View {
        title("Export")
        words("This makes one encrypted file with every item and picture. What is in the Trash is not in it.")
        fields(again:true)
        words("Keep this File Password somewhere safe outside TouchSafe. Without it nobody can open the file, not even you.")
    }
    @ViewBuilder private func ready(_ report: ExportReport) -> some View {
        title("The File Is Ready")
        words("It holds \(report.words). It was read back and checked.")
        if let left = report.left { ProblemLabel(left) }
        words("Choose where to keep it, best not only on this \(Device.name).")
    }
    @ViewBuilder private func stored(_ report: ExportReport) -> some View {
        title("The File Is Saved")
        words("It holds \(report.words).")
        if let left = report.left { ProblemLabel(left) }
        words("Keep its File Password somewhere safe. The file stays as it is today, so make a new one now and then.")
    }

    // Import
    @ViewBuilder private var askingImport: some View {
        title("Import")
        if let source = model.backup.source {
            words("Enter the File Password you chose when you exported this file.")
            HStack(spacing:14) {
                Image(systemName:"lock.doc").font(.title3.weight(.medium)).foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text(source.name).font(.title3).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
            }
            .padding(16).slab()
            fields(again:false)
            BigPasteButton([.plainText]) { copied in
                guard let item = copied.first else { return }
                _ = item.loadObject(ofClass:String.self) { text,_ in
                    guard let text else { return }
                    Task { @MainActor in model.backup.password = text; model.backup.problem = nil }
                }
            }
            .accessibilityLabel("Paste the File Password")
            BigButton("Choose Another File",symbol:"folder",kind:.plain) { choosing = true }
        } else {
            words("Choose a file that TouchSafe exported. What is already here stays as it is.")
        }
    }
    @ViewBuilder private func brought(_ brought: Imported,_ titles: [String]) -> some View {
        title(brought.title)
        words(brought.words)
        if let left = brought.left { ProblemLabel(left) }
        if let trashed = brought.trashed { ProblemLabel(trashed) }
        if !titles.isEmpty {
            VStack(alignment:.leading,spacing:0) {
                ForEach(Array(titles.enumerated()),id:\.offset) { n,title in
                    if n > 0 { Hairline().padding(.leading,16) }
                    Text(title).font(.title3).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:.infinity,minHeight:Metrics.target,alignment:.leading).padding(.horizontal,16).padding(.vertical,4)
                }
            }
            .slab()
        }
    }

    // Parts
    private func title(_ text: String) -> some View {
        Text(text).font(.largeTitle.bold()).foregroundStyle(Theme.ink).fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader)
    }
    private func words(_ text: String) -> some View { Text(text).font(.title3).foregroundStyle(Theme.soft).fixedSize(horizontal:false,vertical:true) }
    private func working(_ text: String) -> some View {
        VStack(alignment:.leading,spacing:14) {
            Text(text).font(.title3).foregroundStyle(Theme.ink)
            ProgressView(value:model.backup.fraction).tint(Theme.accent).scaleEffect(y:2)
        }
        .padding(20).slab()
        .accessibilityElement(children:.combine)
    }
    private func fields(again: Bool) -> some View {
        @Bindable var desk = model.backup
        return VStack(spacing:0) {
            field(again ? "New File Password" : "File Password",$desk.password,.one,last:!again)
            Hairline().padding(.leading,16)
            if again { field("The same File Password again",$desk.again,.two,last:true); Hairline().padding(.leading,16) }
            Button { desk.shown.toggle() } label: {
                Label(desk.shown ? "Cover" : "Show",systemImage:desk.shown ? "eye.slash" : "eye").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
                    .frame(maxWidth:.infinity,minHeight:Metrics.button,alignment:.leading).padding(.horizontal,16)
            }
            .buttonStyle(RowStyle())
            .accessibilityLabel(desk.shown ? "Cover the File Password" : "Show the File Password")
        }
        .slab()
    }
    // The name stays above the text, and the whole row takes the touch.
    private func field(_ title: String,_ text: Binding<String>,_ here: Spot,last: Bool) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.subheadline).foregroundStyle(spot == here ? Theme.accent : Theme.soft).accessibilityHidden(true)
            Group { if model.backup.shown { TextField(title,text:text,prompt:Text("")) } else { SecureField(title,text:text,prompt:Text("")) } }
                .textFieldStyle(.plain).font(.system(.title3,design:.monospaced)).foregroundStyle(Theme.ink)
                .keyboardType(.asciiCapable).textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($spot,equals:here)
                .submitLabel(last ? .go : .next)
                .onSubmit { if !last { spot = .two } else if page == .export { make() } else { bring() } }
                .accessibilityLabel(title)
                .frame(minHeight:28)
        }
        .padding(.horizontal,16).padding(.vertical,10)
        .frame(maxWidth:.infinity,minHeight:76,alignment:.leading)
        .contentShape(Rectangle())
        .onTapGesture { spot = here }
    }
}
