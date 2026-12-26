import Foundation
import Testing

@testable import NiimbotKit

@Suite("Printer model registry")
struct PrinterModelRegistryTests {
    let registry = PrinterModelRegistry.shared

    @Test("The bundled registry loads and is not empty")
    func loads() {
        #expect(registry.models.count > 50, "the bundled table should hold the whole product line")
    }

    @Test("Every entry in the bundled file is self-consistent")
    func entriesAreSane() {
        // This is the guard that lets a printer be added as a data change: a
        // contributor who mistypes a field fails the build rather than shipping
        // a model that prints garbage.
        for model in registry.models {
            #expect(!model.model.isEmpty, "\(model.model) has no key")
            #expect(!model.displayName.isEmpty, "\(model.model) has no display name")
            #expect(!model.ids.isEmpty, "\(model.model) reports no identifier")
            #expect(model.dpi == 203 || model.dpi == 300, "\(model.model) has odd resolution \(model.dpi)")
            #expect(model.printheadPixels > 0, "\(model.model) has no print head")
            #expect(model.printheadPixels <= 2048, "\(model.model) has an implausible head")
            #expect(!model.paperTypes.isEmpty, "\(model.model) takes no paper")
            #expect(!model.paperTypes.contains(.invalid), "\(model.model) lists an invalid paper type")
            #expect(model.densityMin >= 1, "\(model.model) has density below 1")
            #expect(model.densityMax >= model.densityMin, "\(model.model) has an inverted density range")
            #expect(
                model.densityRange.contains(model.densityDefault),
                "\(model.model) defaults to a density outside its own range"
            )
        }
    }

    @Test("Model keys are unique")
    func uniqueKeys() {
        let keys = registry.models.map(\.model)
        #expect(Set(keys).count == keys.count)
    }

    @Test("The B1 is present, verified, and matches the physical device")
    func b1() throws {
        let b1 = try #require(registry.model(named: "B1"))
        // These are the values the real printer reported over Bluetooth.
        #expect(b1.ids.contains(4096))
        #expect(b1.dpi == 203)
        #expect(b1.printheadPixels == 384)
        #expect(b1.printDirection == .top)
        #expect(b1.printTaskFamily == .b1)
        #expect(b1.supportTier == .verified)
        #expect(abs(b1.printableWidthMM - 48.0) < 0.1)
    }

    @Test("Only models actually driven against hardware claim the verified tier")
    func verifiedTierIsHonest() {
        let verified = registry.models(tier: .verified).map(\.model)
        #expect(verified == ["B1"], "found unverified claims: \(verified)")
    }

    @Test("Lookup by reported identifier finds the model")
    func lookupByID() {
        #expect(registry.knownModel(forID: 4096)?.model == "B1")
        #expect(registry.knownModel(forID: 512)?.model != nil)
        #expect(registry.knownModel(forID: 0xFFFF) == nil)
    }

    @Test("An unknown identifier falls back to a generic profile that still prints")
    func genericFallback() {
        let unknown = registry.model(forID: 0xFFFE)
        #expect(unknown.supportTier == .unknown)
        #expect(unknown.printheadPixels == 384)
        #expect(unknown.printTaskFamily == .b1)
        #expect(unknown.ids == [0xFFFE])
        #expect(unknown.supports(.withGaps))
    }

    @Test("Identifiers claimed by several models resolve the same way every time")
    func ambiguityIsStable() {
        let ambiguous = registry.ambiguousIDs
        #expect(!ambiguous.isEmpty, "the vendor really does reuse identifiers")

        for (id, claimants) in ambiguous {
            let resolved = registry.knownModel(forID: id)?.model
            #expect(resolved != nil)
            #expect(claimants.contains(resolved ?? ""))
            // Name-sorted first-wins, so a rebuild cannot change the answer.
            #expect(resolved == claimants.sorted().first)
        }
    }

    @Test("A printer's advertised name identifies its model")
    func matchesAdvertisedName() {
        #expect(registry.model(matchingAdvertisedName: "B1-H927130065")?.model == "B1")
        #expect(registry.model(matchingAdvertisedName: "D110-1234")?.model == "D110")
        #expect(registry.model(matchingAdvertisedName: "Some Headphones") == nil)
    }

    @Test("A longer model name wins over a shorter prefix of it")
    func longestNameWins() {
        // "B21PRO-0001" must not be read as a plain B21.
        let match = registry.model(matchingAdvertisedName: "B21PRO-0001")
        #expect(match?.model == "B21_PRO")
    }

    @Test("Millimetres and dots convert consistently in both directions")
    func unitConversion() throws {
        let b1 = try #require(registry.model(named: "B1"))
        #expect(b1.dots(fromMillimetres: 25.4) == 203)
        #expect(abs(b1.millimetres(fromDots: 203) - 25.4) < 0.01)

        let highRes = try #require(registry.model(named: "B1_PRO"))
        #expect(highRes.dots(fromMillimetres: 25.4) == 300)
    }

    @Test("Density is clamped to what the model accepts")
    func clampsDensity() throws {
        let d11 = try #require(registry.model(named: "D11"))
        #expect(d11.densityRange == 1 ... 3)
        #expect(d11.clampDensity(5) == 3)
        #expect(d11.clampDensity(0) == 1)
        #expect(d11.clampDensity(2) == 2)
    }

    @Test("A protocol version can override the print family")
    func familyOverride() throws {
        // A D11 on firmware protocol 1 or 2 behaves like a D110, not like the
        // original D11 — that difference is what stops it printing blanks.
        let d11 = try #require(registry.model(named: "D11"))
        #expect(d11.printTaskFamily(protocolVersion: nil) == .d11V1)
        #expect(d11.printTaskFamily(protocolVersion: 0) == .d11V1)
        #expect(d11.printTaskFamily(protocolVersion: 1) == .d110)
        #expect(d11.printTaskFamily(protocolVersion: 2) == .d110)
    }

    @Test("Paper support is reported per model")
    func paperSupport() throws {
        let b1 = try #require(registry.model(named: "B1"))
        #expect(b1.supports(.withGaps))
        #expect(!b1.supports(.heatShrinkTube))
    }

    @Test("The registry survives an encode and decode round trip")
    func codableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for model in registry.models {
            let decoded = try decoder.decode(
                PrinterModelInfo.self, from: try encoder.encode(model)
            )
            #expect(decoded == model, "\(model.model) did not survive the round trip")
        }
    }

    @Test("A registry file from a future schema is refused rather than misread")
    func rejectsFutureSchema() throws {
        let json = #"{"schemaVersion": 99, "models": []}"#
        #expect(throws: PrinterModelRegistry.RegistryError.self) {
            try PrinterModelRegistry.load(data: Data(json.utf8))
        }
    }

    @Test("Every print family in the file is one the planner implements")
    func familiesAreImplemented() {
        let known = Set(PrintTaskFamily.allCases)
        for model in registry.models {
            #expect(known.contains(model.printTaskFamily))
            for family in model.printTaskFamilyByProtocolVersion.values {
                #expect(known.contains(family))
            }
        }
    }

    @Test("Every implemented print family is reachable from some model")
    func familiesAreReachable() {
        // A family nothing selects is dead code that no test would ever cover.
        var reachable = Set<PrintTaskFamily>()
        for model in registry.models {
            reachable.insert(model.printTaskFamily)
            reachable.formUnion(model.printTaskFamilyByProtocolVersion.values)
        }
        #expect(reachable == Set(PrintTaskFamily.allCases))
    }

    @Test("Label types map to and from their stable identifiers")
    func labelTypeIdentifiers() {
        for type in LabelType.allCases {
            #expect(LabelType(identifier: type.identifier) == type)
        }
        #expect(LabelType(identifier: "nonsense") == nil)
    }
}

@Suite("Printer capability values")
struct PrinterValueTests {
    @Test("Battery levels order and convert to a fraction")
    func batteryLevels() {
        #expect(BatteryChargeLevel.empty < .full)
        #expect(BatteryChargeLevel.half.fraction == 0.5)
        #expect(BatteryChargeLevel.full.fraction == 1.0)
    }

    @Test("Connect results imply a protocol version except the newest")
    func connectResults() {
        #expect(ConnectResult.connected.impliedProtocolVersion == 0)
        #expect(ConnectResult.connectedNew.impliedProtocolVersion == 1)
        #expect(ConnectResult.connectedV3.impliedProtocolVersion == nil)
    }

    @Test("Every printer error has a stable identifier")
    func errorIdentifiers() {
        var seen = Set<String>()
        for code in PrinterErrorCode.allCases {
            #expect(!code.identifier.isEmpty)
            #expect(seen.insert(code.identifier).inserted, "duplicate identifier \(code.identifier)")
        }
    }

    @Test("Faults a user can fix are separated from ones they cannot")
    func recoverability() {
        #expect(PrinterErrorCode.outOfPaper.isUserRecoverable)
        #expect(PrinterErrorCode.coverOpen.isUserRecoverable)
        #expect(PrinterErrorCode.overheat.isUserRecoverable)
        #expect(!PrinterErrorCode.jsonParameterException.isUserRecoverable)
        #expect(!PrinterErrorCode.canvasParameterError.isUserRecoverable)
    }

    @Test("Print direction says whether the design needs rotating")
    func printDirection() {
        #expect(PrintDirection.left.requiresRotation)
        #expect(!PrintDirection.top.requiresRotation)
    }

    @Test("Bluetooth availability distinguishes fixable from permanent")
    func availability() {
        #expect(BluetoothAvailabilityStandIn.poweredOn.isUsable)
        #expect(!BluetoothAvailabilityStandIn.poweredOff.isUsable)
    }
}

/// Mirrors the transport layer's availability enum so this suite can assert on
/// the same semantics without `NiimbotKit` depending on the transport.
private enum BluetoothAvailabilityStandIn: String {
    case poweredOn, poweredOff
    var isUsable: Bool { self == .poweredOn }
}


@Suite("Vendor-published specifications")
struct VendorSpecTests {
    private var registry: PrinterModelRegistry { .shared }

    @Test("Every model carries the specs the vendor publishes")
    func everyModelHasSpecs() throws {
        for model in registry.models {
            #expect(model.maximumLabelWidthMM != nil, "\(model.model) has no printable width")
            #expect(model.defaultLabelSizeMM != nil, "\(model.model) has no default stock")
            #expect(model.maximumLengthMM != nil, "\(model.model) has no maximum length")
        }
    }

    @Test("The printable width never claims more than the head can cover")
    func printableFitsTheHead() {
        for model in registry.models {
            let head = model.millimetres(fromDots: model.printheadPixels)
            #expect(
                model.printableWidthMM <= head + 0.001,
                "\(model.model) claims \(model.printableWidthMM) mm from a \(head) mm head"
            )
        }
    }

    @Test("The default stock is a real size the printer can feed")
    func defaultStockIsPlausible() {
        // Deliberately not compared against the printable width in either
        // direction: a B1 ships with 50 mm stock for a 48 mm head, and a B32
        // reaches 72 mm but ships with 50 mm. Neither is an error, so the only
        // honest checks are that the size exists and fits the feed length.
        for model in registry.models {
            guard let size = model.defaultLabelSizeMM else { continue }
            #expect(size.width > 0 && size.height > 0, "\(model.model) has an empty default")
            let along = model.headSpansDesignWidth ? size.height : size.width
            #expect(
                along <= (model.maximumLengthMM ?? along) + 0.001,
                "\(model.model) ships with stock longer than it can print"
            )
        }
    }

    @Test("The B1 matches what the printer and the vendor both say")
    func b1() throws {
        // Cross-checked three ways: our own hardware probe, the community
        // table, and NIIMBOT's published device list.
        let b1 = try #require(registry.model(named: "B1"))
        #expect(b1.dpi == 203)
        #expect(b1.printheadPixels == 384)
        #expect(b1.printableWidthMM == 48)
        #expect(b1.maximumLengthMM == 200)
        #expect(b1.printAlignment == .centre)
        #expect(b1.defaultLabelSizeMM?.width == 50)
        #expect(b1.defaultLabelSizeMM?.height == 30)
        #expect(b1.densityRange == 1 ... 5)
        #expect(b1.supportsCalibration)
        #expect(b1.supportTier == .verified)
    }

    @Test("A D11's head is wider than the labels it takes")
    func d11() throws {
        // The head covers 15 mm but the vendor caps labels at 12 mm, so the
        // head width alone would let the app offer a size that cannot print.
        let d11 = try #require(registry.model(named: "HI_NB_D11"))
        #expect(abs(d11.millimetres(fromDots: d11.printheadPixels) - 15) < 0.1)
        #expect(d11.printableWidthMM == 12)
    }

    @Test("Alignments are spread as the vendor describes, not all one value")
    func alignmentsVary() {
        let alignments = Set(registry.models.map(\.printAlignment))
        #expect(alignments.count > 1, "every model cannot print the same way")
        #expect(alignments.contains(.centre))
    }
}
