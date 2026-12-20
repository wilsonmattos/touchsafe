import SwiftUI
import UIKit

// iOS turns the swipe from the edge off together with the title bar. This turns it on again,
// but never on the first page, where it would leave the app without an answer.
struct SwipeBack: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder,context: Context) {}
    final class Finder: UIView, UIGestureRecognizerDelegate {
        private weak var pages: UINavigationController?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var next: UIResponder? = self
            while let now = next, !(now is UINavigationController) { next = now.next }
            pages = next as? UINavigationController
            pages?.interactivePopGestureRecognizer?.delegate = self
            pages?.interactivePopGestureRecognizer?.isEnabled = true
        }
        override func gestureRecognizerShouldBegin(_ swipe: UIGestureRecognizer) -> Bool { (pages?.viewControllers.count ?? 0) > 1 }
    }
}
