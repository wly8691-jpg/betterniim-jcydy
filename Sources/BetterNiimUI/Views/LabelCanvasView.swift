import LabelKit
import SwiftUI

/// The design surface.
///
/// The label is drawn as a physical object with millimetre rulers along two
/// edges, and — when a printer is connected — a line showing exactly how wide
/// that printer's head can actually print. A design can look right on screen
/// and come out clipped, and the only honest place to show that is here.
struct LabelCanvasView: View {
    @Binding var document: LabelDocument
    @Binding var selection: UUID?
    /// Printable width of the connected printer, if there is one.
    var printHeadWidthMM: Double?
    var showsRulers: Bool = true
    var snapsToGuides: Bool = true
    var onBeginChange: () -> Void = {}

    @State private var dragOrigin: LabelRect?
    @State private var resizeOrigin: LabelRect?
    @State private var hasPushedHistory = false
    /// Lines the element currently being moved has caught on.
    @State private var activeGuides: [AlignmentGuide] = []

    /// Width of the ruler gutters.
    private let rulerThickness: CGFloat = 18

    var body: some View {
        GeometryReader { proxy in
            let inset: CGFloat = showsRulers ? rulerThickness : 0
            let available = CGSize(
                width: max(proxy.size.width - inset, 40),
                height: max(proxy.size.height - inset, 40)
            )
            let scale = fittingScale(in: available)
            let canvasSize = CGSize(
                width: document.renderedSize.width * scale,
                height: document.renderedSize.height * scale
            )

            VStack(spacing: 0) {
                if showsRulers {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: inset, height: rulerThickness)
                        Ruler(
                            lengthMM: document.renderedSize.width,
                            scale: scale,
                            axis: .horizontal
                        )
                        .frame(width: canvasSize.width, height: rulerThickness)
                    }
                }

                HStack(spacing: 0) {
                    if showsRulers {
                        Ruler(
                            lengthMM: document.renderedSize.height,
                            scale: scale,
                            axis: .vertical
                        )
                        .frame(width: inset, height: canvasSize.height)
                    }
                    labelSurface(size: canvasSize, scale: scale)
                }
            }
            // Sized to its content, then centred in whatever space is left.
            .frame(width: canvasSize.width + inset, height: canvasSize.height + inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        // Outside the reader, so the space the label is fitted into already
        // excludes the breathing room.
        .padding(24)
        .onTapGesture { selection = nil }
    }

    // MARK: - Surface

    private func labelSurface(size: CGSize, scale: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            LabelPreview(document: document, showsGuides: true, maximumHeight: .infinity)
                .frame(width: size.width, height: size.height)

            // Everything the printer cannot reach, greyed out.
            if let limit = printHeadWidthMM, limit < document.renderedSize.width {
                PrintHeadLimit(
                    limitMM: limit,
                    scale: scale,
                    height: size.height,
                    totalWidth: size.width
                )
            }

            ForEach(document.visibleElements) { element in
                ElementOverlay(
                    element: element,
                    scale: scale,
                    isSelected: element.id == selection
                )
                .onTapGesture { selection = element.id }
                .gesture(dragGesture(for: element, scale: scale))
                // Long press on iOS, right-click on a Mac. The selection also
                // carries a button for the same menu, because a long press is
                // not something a first-time user goes looking for.
                .contextMenu {
                    ElementActions(
                        document: $document,
                        selection: $selection,
                        element: element,
                        onBeginChange: onBeginChange
                    )
                }
            }

            // Drawn above the elements so a line is visible where it crosses
            // one, and below the handles so it never hides a grab target.
            AlignmentGuidesOverlay(guides: activeGuides, scale: scale, size: size)

            if let selected = document.visibleElements.first(where: { $0.id == selection }) {
                ElementActionButton(
                    document: $document,
                    selection: $selection,
                    element: selected,
                    scale: scale,
                    onBeginChange: onBeginChange
                )

                ResizeHandles(frame: selected.frame, scale: scale) { corner, translation in
                    resize(selected, corner: corner, translation: translation, scale: scale)
                } onEnded: {
                    resizeOrigin = nil
                    hasPushedHistory = false
                    activeGuides = []
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .labelPresentation(
            cornerRadius: Design.labelCornerRadius(
                forWidthInPoints: size.width, millimetres: document.renderedSize.width
            )
        )
    }

    private func fittingScale(in available: CGSize) -> CGFloat {
        let size = document.renderedSize
        guard size.width > 0, size.height > 0 else { return 1 }
        return min(available.width / size.width, available.height / size.height)
    }

    // MARK: - Gestures

    private func dragGesture(for element: LabelElement, scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if dragOrigin == nil {
                    dragOrigin = element.frame
                    selection = element.id
                    if !hasPushedHistory {
                        onBeginChange()
                        hasPushedHistory = true
                    }
                }
                guard let origin = dragOrigin, !element.isLocked else { return }

                var moved = origin
                moved.origin.x = origin.x + value.translation.width / scale
                moved.origin.y = origin.y + value.translation.height / scale

                if snapsToGuides {
                    let snap = SnapEngine.snap(
                        moved, to: SnapEngine.guides(for: document, excluding: element.id)
                    )
                    moved = snap.frame
                    activeGuides = snap.active
                }

                update(element.id) { $0.frame = moved }
            }
            .onEnded { _ in
                dragOrigin = nil
                hasPushedHistory = false
                activeGuides = []
            }
    }

    private func resize(
        _ element: LabelElement,
        corner: ResizeHandles.Corner,
        translation: CGSize,
        scale: CGFloat
    ) {
        if resizeOrigin == nil {
            resizeOrigin = element.frame
            if !hasPushedHistory {
                onBeginChange()
                hasPushedHistory = true
            }
        }
        guard let origin = resizeOrigin, !element.isLocked else { return }

        let dx = translation.width / scale
        let dy = translation.height / scale
        var frame = origin
        // A minimum of two millimetres: below that a frame cannot be grabbed
        // again, and the user has effectively deleted the element by accident.
        let minimum = 2.0

        switch corner {
        case .topLeading:
            frame.origin.x = min(origin.x + dx, origin.maxX - minimum)
            frame.origin.y = min(origin.y + dy, origin.maxY - minimum)
            frame.size.width = origin.maxX - frame.origin.x
            frame.size.height = origin.maxY - frame.origin.y
        case .topTrailing:
            frame.origin.y = min(origin.y + dy, origin.maxY - minimum)
            frame.size.width = max(minimum, origin.width + dx)
            frame.size.height = origin.maxY - frame.origin.y
        case .bottomLeading:
            frame.origin.x = min(origin.x + dx, origin.maxX - minimum)
            frame.size.width = origin.maxX - frame.origin.x
            frame.size.height = max(minimum, origin.height + dy)
        case .bottomTrailing:
            frame.size.width = max(minimum, origin.width + dx)
            frame.size.height = max(minimum, origin.height + dy)
        }

        if snapsToGuides {
            let snap = SnapEngine.snap(
                frame, to: SnapEngine.guides(for: document, excluding: element.id)
            )
            frame = snap.frame
            activeGuides = snap.active
        }
        update(element.id) { $0.frame = frame }
    }

    private func update(_ id: UUID, _ change: (inout LabelElement) -> Void) {
        guard var element = document.element(id: id) else { return }
        change(&element)
        document.update(element)
    }
}

/// A millimetre ruler along one edge of the canvas.
private struct Ruler: View {
    let lengthMM: Double
    let scale: CGFloat
    let axis: Axis

    var body: some View {
        Canvas { context, size in
            let step = tickStep
            var value = 0.0
            while value <= lengthMM + 0.001 {
                let position = CGFloat(value) * scale
                let isMajor = value.truncatingRemainder(dividingBy: step * 5) < 0.001
                let length: CGFloat = isMajor ? 8 : 4

                var path = Path()
                if axis == .horizontal {
                    path.move(to: CGPoint(x: position, y: size.height - length))
                    path.addLine(to: CGPoint(x: position, y: size.height))
                } else {
                    path.move(to: CGPoint(x: size.width - length, y: position))
                    path.addLine(to: CGPoint(x: size.width, y: position))
                }
                context.stroke(
                    path,
                    with: .color(.secondary.opacity(isMajor ? 0.7 : 0.35)),
                    lineWidth: 0.75
                )
                value += step
            }
        }
        .accessibilityHidden(true)
    }

    /// Tick spacing that stays legible however far the canvas is zoomed out.
    private var tickStep: Double {
        let pointsPerMM = Double(scale)
        if pointsPerMM > 8 { return 1 }
        if pointsPerMM > 3 { return 2 }
        return 5
    }
}

/// The part of the label this printer physically cannot reach.
///
/// Shown as a hatched band with a labelled edge rather than as a warning: the
/// design is not wrong, it simply will not all fit on this machine, and the
/// user needs to see *where* the edge falls.
private struct PrintHeadLimit: View {
    let limitMM: Double
    let scale: CGFloat
    let height: CGFloat
    let totalWidth: CGFloat

    var body: some View {
        // The head is centred on the paper path, so the strip it cannot reach
        // is split between the two edges rather than gathered at one of them.
        let unreachable = max(0, totalWidth - CGFloat(limitMM) * scale)
        let side = unreachable / 2

        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(.red.opacity(0.10))
                .frame(width: side, height: height)

            Rectangle()
                .fill(.red.opacity(0.10))
                .frame(width: side, height: height)
                .offset(x: totalWidth - side)

            Rectangle()
                .fill(.red.opacity(0.7))
                .frame(width: 1, height: height)
                .offset(x: side)

            Rectangle()
                .fill(.red.opacity(0.7))
                .frame(width: 1, height: height)
                .offset(x: totalWidth - side)
        }
        .allowsHitTesting(false)
        .accessibilityLabel(
            Text("This printer can print \(formattedMillimetres(limitMM)) across", bundle: .module)
        )
    }
}

/// The selection outline drawn over an element.
private struct ElementOverlay: View {
    let element: LabelElement
    let scale: CGFloat
    let isSelected: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .strokeBorder(
                isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear),
                lineWidth: 1.5
            )
            .background(
                Rectangle().fill(.white.opacity(0.001))
            )
            .frame(
                width: CGFloat(element.frame.width) * scale,
                height: CGFloat(element.frame.height) * scale
            )
            .rotationEffect(.degrees(element.rotation))
            .position(
                x: CGFloat(element.frame.midX) * scale,
                y: CGFloat(element.frame.midY) * scale
            )
    }
}

/// Corner grips for resizing the selected element.
struct ResizeHandles: View {
    enum Corner: CaseIterable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing
    }

    let frame: LabelRect
    let scale: CGFloat
    var onResize: (Corner, CGSize) -> Void
    var onEnded: () -> Void

    private let handleSize: CGFloat = 16

    var body: some View {
        ForEach(Corner.allCases, id: \.self) { corner in
            Circle()
                .fill(.background)
                .overlay { Circle().strokeBorder(.tint, lineWidth: 2) }
                .frame(width: handleSize, height: handleSize)
                .position(position(for: corner))
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { onResize(corner, $0.translation) }
                        .onEnded { _ in onEnded() }
                )
                .accessibilityHidden(true)
        }
    }

    private func position(for corner: Corner) -> CGPoint {
        switch corner {
        case .topLeading:
            CGPoint(x: CGFloat(frame.x) * scale, y: CGFloat(frame.y) * scale)
        case .topTrailing:
            CGPoint(x: CGFloat(frame.maxX) * scale, y: CGFloat(frame.y) * scale)
        case .bottomLeading:
            CGPoint(x: CGFloat(frame.x) * scale, y: CGFloat(frame.maxY) * scale)
        case .bottomTrailing:
            CGPoint(x: CGFloat(frame.maxX) * scale, y: CGFloat(frame.maxY) * scale)
        }
    }
}

/// The lines a dragged element is currently lined up with.
///
/// Drawn only while something is moving, and only for the lines that actually
/// caught. A canvas showing every possible alignment at all times is noise; a
/// line that appears at the moment two things line up is the whole point.
private struct AlignmentGuidesOverlay: View {
    let guides: [AlignmentGuide]
    let scale: CGFloat
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(guides.enumerated()), id: \.offset) { _, guide in
                let position = CGFloat(guide.position) * scale
                Rectangle()
                    .fill(tint(for: guide.source))
                    .frame(
                        width: guide.axis == .vertical ? 1 : size.width,
                        height: guide.axis == .vertical ? size.height : 1
                    )
                    .offset(
                        x: guide.axis == .vertical ? position : 0,
                        y: guide.axis == .vertical ? 0 : position
                    )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A centre line reads differently from an edge, so it is coloured
    /// differently: lining two things up on their middles is a distinct
    /// intention from butting their edges together.
    private func tint(for source: AlignmentGuide.Source) -> Color {
        switch source {
        case .margin, .elementEdge: Design.guideTint
        case .labelCentre, .elementCentre: .pink.opacity(0.85)
        }
    }
}


/// The menu button that sits on a selected element.
///
/// Placed just outside the selection's top-right corner, and nudged back inside
/// when the element is near an edge so it never lands off the canvas.
private struct ElementActionButton: View {
    @Binding var document: LabelDocument
    @Binding var selection: UUID?
    let element: LabelElement
    let scale: CGFloat
    var onBeginChange: () -> Void

    private let diameter: CGFloat = 32

    var body: some View {
        Menu {
            ElementActions(
                document: $document,
                selection: $selection,
                element: element,
                onBeginChange: onBeginChange
            )
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: diameter, height: diameter)
                .contentShape(.circle)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .accessibilityLabel(Text("More", bundle: .module))
        .offset(
            x: max(0, CGFloat(element.frame.maxX) * scale - diameter / 2),
            y: max(0, CGFloat(element.frame.y) * scale - diameter / 2)
        )
    }
}
