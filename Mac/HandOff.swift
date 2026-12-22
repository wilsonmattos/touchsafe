import AppKit

// The one place that asks macOS to hand something to AirDrop, Messages or Mail. Tests replace both steps, so that nothing opens
// on the screen and nothing leaves. The window it hangs on comes from the service's delegate (SendOut, Handover).
@MainActor enum HandOff {
    static var can: @MainActor (_ way: NSSharingService.Name,_ items: [Any]) -> Bool = { NSSharingService(named:$0)?.canPerform(withItems:$1) == true }
    static var perform: @MainActor (_ service: NSSharingService,_ way: NSSharingService.Name,_ items: [Any]) -> Void = { service,_,items in service.perform(withItems:items) }
}
