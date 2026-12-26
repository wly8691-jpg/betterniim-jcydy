import LabelKit
import SwiftUI

/// What you can do to one thing on a label.
///
/// Shared by the inspector and the canvas so the two never drift. On the canvas
/// this is reached two ways: a button on the selection itself, and a long press
/// (or right-click on a Mac). Tapping is left alone deliberately — a tap has to
/// keep selecting, or dragging something becomes impossible.
struct ElementActions: View {
    @Binding var document: LabelDocument
    @Binding var selection: UUID?
    let element: LabelElement
    /// Called before any change, so the editor can push an undo step.
    var onBeginChange: () -> Void = {}

    var body: some View {
        Group {
            Button {
                onBeginChange()
                centreHorizontally()
            } label: {
                Label {
                    Text("Centre across", bundle: .module)
                } icon: {
                    Image(systemName: "align.horizontal.center")
                }
            }
            Button {
                onBeginChange()
                fillContentArea()
            } label: {
                Label {
                    Text("Fill the label", bundle: .module)
                } icon: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
            }

            Divider()

            Button {
                onBeginChange()
                document.bringToFront(id: element.id)
            } label: {
                Label {
                    Text("Bring to front", bundle: .module)
                } icon: {
                    Image(systemName: "square.3.stack.3d.top.filled")
                }
            }
            Button {
                onBeginChange()
                document.sendToBack(id: element.id)
            } label: {
                Label {
                    Text("Send to back", bundle: .module)
                } icon: {
                    Image(systemName: "square.3.stack.3d.bottom.filled")
                }
            }
            Button {
                onBeginChange()
                duplicate()
            } label: {
                Label {
                    Text("Duplicate", bundle: .module)
                } icon: {
                    Image(systemName: "plus.square.on.square")
                }
            }

            Divider()

            Button(role: .destructive) {
                onBeginChange()
                document.remove(id: element.id)
                selection = nil
            } label: {
                Label {
                    Text("Delete", bundle: .module)
                } icon: {
                    Image(systemName: "trash")
                }
            }
        }
    }

    // MARK: - Actions

    private func centreHorizontally() {
        var moved = element
        moved.frame.origin.x = document.contentBounds.midX - moved.frame.width / 2
        document.update(moved)
    }

    private func fillContentArea() {
        var filled = element
        filled.frame = document.contentBounds
        document.update(filled)
    }

    private func duplicate() {
        // Offset so the copy is visibly a second object rather than looking
        // like nothing happened.
        var copy = element
        copy.id = UUID()
        copy.frame.origin.x += 2
        copy.frame.origin.y += 2
        document.add(copy)
        selection = copy.id
    }
}
