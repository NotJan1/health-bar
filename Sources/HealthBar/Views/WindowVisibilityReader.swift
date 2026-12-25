import AppKit
import SwiftUI

/// Reports whether the window containing this view is on screen.
///
/// `MenuBarExtra` keeps the panel's view and window alive while the panel is
/// closed, so the view existing says nothing about whether anyone can see it.
struct WindowVisibilityReader: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> NSView { Probe(onChange: onChange) }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Probe: NSView {
        private let onChange: (Bool) -> Void
        private var visible: Bool?

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            NotificationCenter.default.removeObserver(self)
            guard let newWindow else { return }
            NotificationCenter.default.addObserver(
                self, selector: #selector(report),
                name: NSWindow.didChangeOcclusionStateNotification, object: newWindow
            )
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            report()
        }

        @objc private func report() {
            let now = window.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false
            guard now != visible else { return }
            visible = now
            // Deferred: this can run during a SwiftUI layout pass, where
            // publishing a change isn't allowed.
            DispatchQueue.main.async { [onChange] in onChange(now) }
        }
    }
}
