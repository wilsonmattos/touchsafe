import SwiftUI

// Only what there is to set. Each later part of the app brings its own group.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo:.title3) private var sign: CGFloat = 28        // how wide the symbols in front of the words are
    private var signs: CGFloat { min(sign,62) }
    var body: some View {
        if let page = model.backup.page { BackupView(page:page).presentationBackground(Theme.paper) } else { settings }
    }
    private var settings: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                Text("Settings").font(.largeTitle.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader).padding(.top,24)
                Text("Look").sectionTitle()
                VStack(spacing:0) {
                    ForEach(Look.allCases,id:\.self) { look in
                        if look != Look.allCases.first { Hairline().padding(.leading,30+signs) }
                        Button { model.look = look } label: { row(look) }
                            .buttonStyle(RowStyle())
                            .accessibilityLabel(look.title)
                            .accessibilityAddTraits(model.look == look ? .isSelected : [])
                    }
                }
                .slab()
                PinRows(signs:signs)
                CloudSettings()
                BackupRows(signs:signs)
                #if os(macOS)
                TextSizeChoice()
                UpdateRows(signs:signs)
                #endif
                Text("About").sectionTitle()
                HStack(spacing:14) {
                    AppMark(size:52)
                    VStack(alignment:.leading,spacing:2) {
                        Text("TouchSafe").font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text("Version \(AppVersion.shown)").font(.body).foregroundStyle(Theme.soft)
                    }
                    Spacer(minLength:0)
                }
                .padding(16).slab()
                .accessibilityElement(children:.combine)
            }
            .padding(.horizontal,Metrics.gap).padding(.bottom,Metrics.gap)
            .column()
        }
        .paper()
        .safeAreaInset(edge:.bottom,spacing:0) { BottomBar { BigButton("Done") { model.settings = false } } }
        .messages(when:model.desk.page == nil && !model.showsCover)
        .cloudPages(when:true)
        .presentationBackground(Theme.paper)
    }
    private func row(_ look: Look) -> some View {
        HStack(spacing:14) {
            Image(systemName:look.symbol).font(.title3.weight(.medium)).foregroundStyle(Theme.accent).frame(width:signs)
            Text(look.title).font(.title3).foregroundStyle(Theme.ink).frame(maxWidth:.infinity,alignment:.leading)
            if model.look == look { Image(systemName:"checkmark").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent) }
        }
        .padding(.horizontal,16).padding(.vertical,10).frame(minHeight:Metrics.button)
    }
}
