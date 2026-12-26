import Foundation
import LabelKit
import NiimbotKit

/// What size the stock on a given roll is.
///
/// The dimensions are written on the roll's RFID tag, but the printer keeps
/// them to itself — it uses them for its own gap calibration and never puts
/// them on the wire. The NIIMBOT app gets around this by sending the roll's
/// barcode to NIIMBOT's server and being told the answer.
///
/// BetterNiim has no account and no server, and says so on its About screen, so
/// that route is closed on purpose. Instead it learns: the barcode is a product
/// code, not a serial, so every 50 × 30 roll a teacher ever buys carries the
/// same one. The first time a design is printed on a roll, that size is
/// remembered against its barcode, and from then on new labels start at the
/// right size on their own — including on a fresh roll of the same stock.
///
/// The cost is that the very first print on an unfamiliar roll is not
/// pre-sized. The benefit is that nothing about the classroom leaves the device.
struct RollSizeMemory {
    private let defaults: UserDefaults
    private static let key = "betterniim.rollSizes"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The size remembered for a roll, if one is.
    func size(forBarcode barcode: String) -> LabelSize? {
        guard let stored = stored[normalise(barcode)] else { return nil }
        return LabelSize(width: stored[0], height: stored[1])
    }

    /// Remember what is loaded, so the next new label starts at this size.
    func remember(_ size: LabelSize, forBarcode barcode: String) {
        let key = normalise(barcode)
        guard !key.isEmpty, size.width > 0, size.height > 0 else { return }
        var table = stored
        table[key] = [size.width, size.height]
        defaults.set(table, forKey: Self.key)
    }

    func forget(barcode: String) {
        var table = stored
        table[normalise(barcode)] = nil
        defaults.set(table, forKey: Self.key)
    }

    private var stored: [String: [Double]] {
        defaults.dictionary(forKey: Self.key) as? [String: [Double]] ?? [:]
    }

    private func normalise(_ barcode: String) -> String {
        barcode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}
