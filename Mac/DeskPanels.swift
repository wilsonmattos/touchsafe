import AppKit

extension Desk {
    // Every panel of macOS for choosing or saving opens here, but Save as File… (SaveFile.swift), which ends with its sending.
    // An answer after a lock, or in a newer opening, reaches nobody (SystemPanel). nil: Cancel.
    func ask(_ make: () -> NSSavePanel,answered: @escaping @MainActor (URL?) -> Void) {
        let asked = SystemPanel(model)
        guard asked.open else { return }
        openPanel = Self.show(make) { [weak self] place in
            guard let self else { return }
            asked.answer(model) { self.openPanel = nil; answered(place) }
        }
    }
    // Tests replace it, so that nothing opens on the screen.
    static var show: @MainActor (_ make: () -> NSSavePanel,_ answer: @escaping @MainActor (URL?) -> Void) -> NSSavePanel? = { make,answer in
        let panel = make()
        panel.begin { how in MainActor.assumeIsolated { answer(how == .OK ? panel.url : nil) } }
        return panel
    }
}
