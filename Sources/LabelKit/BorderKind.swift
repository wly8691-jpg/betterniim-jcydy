import Foundation

/// A decorative frame drawn around the edge of a label.
///
/// All of these are geometry, not artwork. A border has to sit on the edge of a
/// 12 mm tape and a 75 mm badge and look deliberate on both, and a drawing
/// cannot do that: scale a scalloped edge onto a long thin label and the
/// semicircles become ellipses, stretch bunting and the triangles lean. So a
/// border is evaluated at the label's real size, and its motifs stay the size
/// they were drawn whatever they are wrapped around.
public enum BorderKind: String, Codable, Hashable, Sendable, CaseIterable {
    // MARK: Rules

    case line
    case double
    case triple
    case thickThin
    case thinThick
    case rounded
    case dashed
    case dotted
    case dashDot
    case hairlineInset
    case sketchy

    // MARK: Corners and cutouts

    case corners
    case cut
    case ticket
    case tab
    case brackets

    // MARK: Profiles

    case scallop
    case scallopInward
    case doubleScallop
    case wave
    case zigzag
    case ricRac
    case rope
    case chain
    case loops
    case chevrons
    case castle
    case steps
    case spikes
    case grass
    case bubbles

    // MARK: Motifs

    case stars
    case hearts
    case flowers
    case daisies
    case leaves
    case apples
    case pencils
    case suns
    case clouds
    case raindrops
    case snowflakes
    case paws
    case balloons
    case bows
    case crowns
    case candies
    case beads
    case diamonds
    case pennants
    case checks
    case plusses

    // MARK: Flourishes

    case vine
    case ivy
    case laurel
    case rosevine
    case curls
    case swirls
    case filigree
    case lace
    case garland
    case petals
    case ribbon
    case ornateCorners

    // MARK: Paper

    case notebook
    case grid
    case graph
    case dottedGrid
    case filmstrip
    case stitch

    /// How the picker groups these.
    public enum Family: String, Hashable, Sendable, CaseIterable {
        case rules
        case corners
        case profiles
        case flourishes
        case motifs
        case paper
    }

    public var family: Family {
        switch self {
        case .line, .double, .triple, .thickThin, .thinThick, .rounded,
             .dashed, .dotted, .dashDot, .hairlineInset, .sketchy:
            .rules
        case .corners, .cut, .ticket, .tab, .brackets:
            .corners
        case .scallop, .scallopInward, .doubleScallop, .wave, .zigzag, .ricRac,
             .rope, .chain, .loops, .chevrons, .castle, .steps, .spikes,
             .grass, .bubbles:
            .profiles
        case .stars, .hearts, .flowers, .daisies, .leaves, .apples, .pencils,
             .suns, .clouds, .raindrops, .snowflakes, .paws, .balloons, .bows,
             .crowns, .candies, .beads, .diamonds, .pennants, .checks, .plusses:
            .motifs
        case .vine, .ivy, .laurel, .rosevine, .curls, .swirls, .filigree,
             .lace, .garland, .petals, .ribbon, .ornateCorners:
            .flourishes
        case .notebook, .grid, .graph, .dottedGrid, .filmstrip, .stitch:
            .paper
        }
    }

    /// Whether this style repeats something whose size is worth controlling.
    public var hasMotif: Bool {
        switch family {
        case .rules, .corners: false
        case .profiles, .flourishes, .motifs, .paper: true
        }
    }

    /// The motif drawn along the edge, where the style is a row of things.
    var motif: BorderMotif? {
        switch self {
        case .stars: .star
        case .hearts: .heart
        case .flowers: .flower
        case .daisies: .daisy
        case .leaves: .leaf
        case .apples: .apple
        case .pencils: .pencil
        case .suns: .sun
        case .clouds: .cloud
        case .raindrops: .raindrop
        case .snowflakes: .snowflake
        case .paws: .paw
        case .balloons: .balloon
        case .bows: .bow
        case .crowns: .crown
        case .candies: .candy
        case .beads: .bead
        case .diamonds: .diamond
        case .pennants: .pennant
        case .checks: .check
        case .plusses: .plus
        default: nil
        }
    }
}

/// One repeated drawing in a motif border.
enum BorderMotif {
    case star, heart, flower, daisy, leaf, apple, pencil, sun, cloud, raindrop
    case snowflake, paw, balloon, bow, crown, candy, bead, diamond, pennant
    case check, plus
}
