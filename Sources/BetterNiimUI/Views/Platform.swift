import CoreTransferable
import LabelKit
import SwiftUI
import UniformTypeIdentifiers

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// Small cross-platform shims.
//
// BetterNiim runs on iPhone, iPad and Mac from one source tree, and the handful
// of places where AppKit and UIKit disagree are collected here rather than
// scattered as `#if os` through the views.

extension ShapeStyle where Self == Color {
    /// The background behind grouped content.
    ///
    /// True black in dark mode rather than the system's dark grey. The whole
    /// interface is a frame around a white rectangle, and on an OLED iPhone a
    /// grey surround reads as a lit panel competing with the label. Black lets
    /// the label be the only thing emitting light.
    static var secondarySystemBackgroundCompat: Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? .black : .secondarySystemBackground
        })
        #else
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? .black
                : .underPageBackgroundColor
        })
        #endif
    }

    /// The background of a grouped content well.
    static var groupedBackgroundCompat: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
}

extension Color {
    init(_ style: PlatformColorToken) {
        self = style.color
    }
}

/// Named background tokens, so views can ask for one without an `#if`.
enum PlatformColorToken {
    case secondarySystemBackgroundCompat
    case groupedBackgroundCompat

    var color: Color {
        switch self {
        case .secondarySystemBackgroundCompat: .secondarySystemBackgroundCompat
        case .groupedBackgroundCompat: .groupedBackgroundCompat
        }
    }
}

/// The document type BetterNiim reads and writes.
public extension UTType {
    static let betterNiimLabel = UTType(
        exportedAs: "place.slop.betterniim.label", conformingTo: .json
    )
}

/// A label design, for sharing and for the Files app.
struct LabelDocumentFile: Transferable {
    let document: LabelDocument

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .betterNiimLabel) { file in
            try file.document.encoded()
        }
        .suggestedFileName { file in
            let name = file.document.name.isEmpty ? "Label" : file.document.name
            return "\(name).betterniim"
        }

        // A PNG alongside, so sharing into Messages or Notes gives something a
        // recipient can actually look at rather than a file they cannot open.
        DataRepresentation(exportedContentType: .png) { file in
            let bitmap = try LabelRenderer.render(
                file.document,
                options: RenderOptions(symbolProvider: StencilProvider.shared)
            )
            guard let data = ImageLoader.pngData(from: bitmap, scale: 4) else {
                throw CocoaError(.fileWriteUnknown)
            }
            return data
        }
        .suggestedFileName { file in
            let name = file.document.name.isEmpty ? "Label" : file.document.name
            return "\(name).png"
        }
    }
}

/// Where a sheet should sit on this platform.
extension View {
    /// Present a sheet at a size that suits the platform.
    ///
    /// On iPhone a detent keeps the design visible behind the sheet; on iPad and
    /// Mac a fixed size reads better than a sheet that fills the window.
    func printSheetPresentation() -> some View {
        #if os(iOS)
        presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(.regularMaterial)
        #else
        frame(minWidth: 460, minHeight: 520)
        #endif
    }
}
