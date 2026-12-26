import Foundation

/// The kind of foil that a printing uses instead of the usual one.
///
/// Scryfall only knows this about a printing as a whole. If that also comes in other finishes, it's just
/// about the foil one.
nonisolated enum FoilTreatment: String, CaseIterable, Sendable {
    // The raw values are Scryfall's promo types.
    case chocoboTrack = "chocobotrackfoil"
    case confetti = "confettifoil"
    case cosmic = "cosmicfoil"
    case dazzle = "dazzlefoil"
    case doubleRainbow = "doublerainbow"
    case dragonscale = "dragonscalefoil"
    case embossed
    case facet = "facetfoil"
    case firstPlace = "firstplacefoil"
    case fracture = "fracturefoil"
    case galaxy = "galaxyfoil"
    case gilded
    case gleamingGold = "gleaminggold"
    case halo = "halofoil"
    case invisibleInk = "invisibleink"
    case mana = "manafoil"
    case neonInk = "neonink"
    // Goes before `raised`, because these cards are both.
    case oilSlick = "oilslick"
    case rainbow = "rainbowfoil"
    case raised = "raisedfoil"
    case ripple = "ripplefoil"
    case silver = "silverfoil"
    case silverScroll = "silverscroll"
    case singularity = "singularityfoil"
    case stepAndCompleat = "stepandcompleat"
    case surge = "surgefoil"
    case textured

    /// The first treatment among a printing's promo types, if there is one.
    init?(promoTypes: [String]) {
        guard let treatment = Self.allCases.first(where: { promoTypes.contains($0.rawValue) }) else {
            return nil
        }
        self = treatment
    }

    var name: LocalizedStringResource {
        switch self {
        case .chocoboTrack: "Chocobo Track Foil"
        case .confetti: "Confetti Foil"
        case .cosmic: "Cosmic Foil"
        case .dazzle: "Dazzle Foil"
        case .doubleRainbow: "Double Rainbow Foil"
        case .dragonscale: "Dragonscale Foil"
        case .embossed: "Embossed Foil"
        case .facet: "Facet Foil"
        case .firstPlace: "First-Place Foil"
        case .fracture: "Fracture Foil"
        case .galaxy: "Galaxy Foil"
        case .gilded: "Gilded Foil"
        case .gleamingGold: "Gleaming Gold Foil"
        case .halo: "Halo Foil"
        case .invisibleInk: "Invisible Ink Foil"
        case .mana: "Mana Foil"
        case .neonInk: "Neon Ink Foil"
        case .oilSlick: "Oil Slick Raised Foil"
        case .rainbow: "Rainbow Foil"
        case .raised: "Raised Foil"
        case .ripple: "Ripple Foil"
        case .silver: "Silver Foil"
        case .silverScroll: "Silver Scroll Foil"
        case .singularity: "Singularity Foil"
        case .stepAndCompleat: "Step-and-Compleat Foil"
        case .surge: "Surge Foil"
        case .textured: "Textured Foil"
        }
    }
}
