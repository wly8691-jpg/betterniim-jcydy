// swift-tools-version: 6.2
import PackageDescription

// BetterNiim is split into layered libraries so that everything below the UI is
// testable without a simulator, a printer, or a display:
//
//   NiimbotKit        pure value types and byte-level protocol. Foundation only.
//   NiimbotTransport  the wire: CoreBluetooth, plus an in-process printer simulator.
//   LabelKit          the label document model and its deterministic renderer.
//   StencilKit        the template and clipart catalogue.
//   BetterNiimUI      SwiftUI, SwiftData, and the view models.
//
// The app target in App/ is a thin shell around BetterNiimUI.

let package = Package(
    name: "BetterNiim",
    defaultLocalization: "en",
    platforms: [
        .iOS("26.0"),
        .macOS("26.0"),
    ],
    products: [
        .library(name: "NiimbotKit", targets: ["NiimbotKit"]),
        .library(name: "NiimbotTransport", targets: ["NiimbotTransport"]),
        .library(name: "LabelKit", targets: ["LabelKit"]),
        .library(name: "StencilKit", targets: ["StencilKit"]),
        .library(name: "BetterNiimUI", targets: ["BetterNiimUI"]),
        .executable(name: "bnctl", targets: ["bnctl"]),
        .executable(name: "stencilgen", targets: ["stencilgen"]),
    ],
    targets: [
        .target(
            name: "NiimbotKit",
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "NiimbotTransport",
            dependencies: ["NiimbotKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "LabelKit",
            dependencies: ["NiimbotKit"],
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "StencilKit",
            dependencies: ["LabelKit"],
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "BetterNiimUI",
            dependencies: ["NiimbotKit", "NiimbotTransport", "LabelKit", "StencilKit"],
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "bnctl",
            dependencies: ["NiimbotKit", "NiimbotTransport", "LabelKit", "StencilKit"],
            path: "Tools/bnctl",
            exclude: ["Support"],
            swiftSettings: [.swiftLanguageMode(.v6)],
            // macOS grants Bluetooth only to a binary that carries a usage
            // description and a signature. Embedding the plist in __TEXT lets a
            // plain command-line tool qualify; `make bnctl` signs it afterwards.
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Tools/bnctl/Support/Info.plist",
                ])
            ]
        ),

        .executableTarget(
            name: "stencilgen",
            dependencies: ["StencilKit", "LabelKit"],
            path: "Tools/stencilgen",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),

        .testTarget(
            name: "NiimbotKitTests",
            dependencies: ["NiimbotKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "NiimbotTransportTests",
            dependencies: ["NiimbotTransport", "NiimbotKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "LabelKitTests",
            dependencies: ["LabelKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "StencilKitTests",
            dependencies: ["StencilKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "BetterNiimUITests",
            dependencies: ["BetterNiimUI", "NiimbotTransport"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
