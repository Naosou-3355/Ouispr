// OuisprCore/Sources/OuisprCore/NameCorrection/NameLexicon.swift
// The proper nouns the contextual name pass may write (lot 1.12).
import Foundation

/// One proper noun the pass may restore, with the few words that tell the model
/// what it is.
public struct NameLexiconEntry: Equatable, Sendable {
    /// The spelling written when the model picks it: `Cartier`.
    public let name: String
    /// What the name is, in a few words: `marque de joaillerie`. Shown to the model
    /// beside the candidate sentence; it is what lets a 3B model tell the brand from
    /// the word that sounds like it.
    public let hint: String

    public init(name: String, hint: String) {
        self.name = name
        self.hint = hint
    }
}

/// The names the pass knows: the user's vocabulary, then a built-in list.
///
/// ### Why a list at all
///
/// The pass can only restore a name it knows. Parakeet writes what it heard, and a
/// brand it never learned comes out as the French word that sounds closest —
/// `Cartier` as `quartier`. Nothing in the transcript says a name was meant; the list
/// is what gives the finder something to compare against.
///
/// ### What belongs in the built-in list
///
/// Names an engine plausibly turns into **another spelling**: a brand that sounds
/// like a common word, or whose spelling French does not predict. A name that is
/// also an everyday word spelled the same way (`Orange`, `Total`, `Président`,
/// `Signal`) is left out on purpose: the finder proposes a lowercase `orange`, so
/// every dictation about fruit would pay a model call (about 0.6 s). A user who needs
/// one adds it to their vocabulary.
public enum NameLexicon {

    /// The hint given for a term of the user's own vocabulary, whose nature the app
    /// does not know.
    public static let userTermHint = "nom propre du vocabulaire de l'utilisateur"

    /// The user's terms first, so a term they taught wins a tie with the built-in
    /// list, then the built-in names not already there.
    public static func entries(userTerms: [String]) -> [NameLexiconEntry] {
        var seen = Set<String>()
        var result: [NameLexiconEntry] = []
        for term in userTerms {
            let key = SpellingSimilarity.fold(term)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            result.append(NameLexiconEntry(name: term, hint: userTermHint))
        }
        for entry in builtIn where seen.insert(SpellingSimilarity.fold(entry.name)).inserted {
            result.append(entry)
        }
        return result
    }

    /// Names that come out of a French dictation misspelled as other words.
    public static let builtIn: [NameLexiconEntry] = [
        // Jewellery, fashion, beauty
        .init(name: "Cartier", hint: "marque de joaillerie"),
        .init(name: "Boucheron", hint: "marque de joaillerie"),
        .init(name: "Chaumet", hint: "marque de joaillerie"),
        .init(name: "Mauboussin", hint: "marque de joaillerie"),
        .init(name: "Swarovski", hint: "marque de bijoux en cristal"),
        .init(name: "Tiffany", hint: "marque de joaillerie"),
        .init(name: "Bulgari", hint: "marque de joaillerie"),
        .init(name: "Rolex", hint: "marque de montres"),
        .init(name: "Omega", hint: "marque de montres"),
        .init(name: "Hermès", hint: "marque de luxe"),
        .init(name: "Chanel", hint: "marque de mode et parfum"),
        .init(name: "Dior", hint: "marque de mode et parfum"),
        .init(name: "Gucci", hint: "marque de mode"),
        .init(name: "Prada", hint: "marque de mode"),
        .init(name: "Céline", hint: "marque de mode"),
        .init(name: "Lacoste", hint: "marque de vêtements"),
        .init(name: "Longchamp", hint: "marque de sacs"),
        .init(name: "Sézane", hint: "marque de vêtements"),
        .init(name: "Maje", hint: "marque de vêtements"),
        .init(name: "Sandro", hint: "marque de vêtements"),
        .init(name: "Zara", hint: "magasin de vêtements"),
        .init(name: "Kiabi", hint: "magasin de vêtements"),
        .init(name: "Celio", hint: "magasin de vêtements"),
        .init(name: "Nike", hint: "marque de sport"),
        .init(name: "Adidas", hint: "marque de sport"),
        .init(name: "Decathlon", hint: "magasin de sport"),
        .init(name: "Sephora", hint: "magasin de cosmétiques"),
        .init(name: "Nocibé", hint: "magasin de parfums"),
        .init(name: "Guerlain", hint: "marque de parfums"),
        .init(name: "Lancôme", hint: "marque de cosmétiques"),
        // Tech, apps, services
        .init(name: "Apple", hint: "marque d'informatique (iPhone, Mac)"),
        .init(name: "Claude", hint: "assistant d'intelligence artificielle"),
        .init(name: "ChatGPT", hint: "assistant d'intelligence artificielle"),
        .init(name: "Mistral", hint: "entreprise d'intelligence artificielle"),
        .init(name: "Google", hint: "moteur de recherche"),
        .init(name: "Samsung", hint: "marque de téléphones"),
        .init(name: "Netflix", hint: "service de vidéo à la demande"),
        .init(name: "Spotify", hint: "service de musique"),
        .init(name: "Deezer", hint: "service de musique"),
        .init(name: "WhatsApp", hint: "messagerie"),
        .init(name: "Instagram", hint: "réseau social"),
        .init(name: "TikTok", hint: "réseau social"),
        .init(name: "LinkedIn", hint: "réseau social professionnel"),
        .init(name: "Notion", hint: "application de notes"),
        .init(name: "Slack", hint: "messagerie d'équipe"),
        .init(name: "Uber", hint: "service de VTC"),
        .init(name: "Airbnb", hint: "location de logements"),
        .init(name: "Booking", hint: "réservation d'hôtels"),
        .init(name: "Deliveroo", hint: "livraison de repas"),
        .init(name: "Vinted", hint: "site de vente de vêtements d'occasion"),
        .init(name: "Leboncoin", hint: "site de petites annonces"),
        .init(name: "Doctolib", hint: "prise de rendez-vous médicaux"),
        .init(name: "Lydia", hint: "application de paiement"),
        .init(name: "Revolut", hint: "banque en ligne"),
        .init(name: "Qonto", hint: "banque en ligne"),
        .init(name: "Amazon", hint: "site de vente en ligne"),
        .init(name: "Fnac", hint: "magasin de produits culturels"),
        .init(name: "Darty", hint: "magasin d'électroménager"),
        .init(name: "Ikea", hint: "magasin de meubles"),
        .init(name: "SFR", hint: "opérateur téléphonique"),
        .init(name: "Bouygues", hint: "opérateur téléphonique"),
        // Food and retail
        .init(name: "Leclerc", hint: "supermarché"),
        .init(name: "Carrefour", hint: "supermarché"),
        .init(name: "Auchan", hint: "supermarché"),
        .init(name: "Monoprix", hint: "supermarché"),
        .init(name: "Picard", hint: "magasin de surgelés"),
        .init(name: "Danone", hint: "marque de yaourts"),
        .init(name: "Nutella", hint: "pâte à tartiner"),
        .init(name: "Nespresso", hint: "marque de café"),
        // Cars
        .init(name: "Peugeot", hint: "marque de voitures"),
        .init(name: "Renault", hint: "marque de voitures"),
        .init(name: "Citroën", hint: "marque de voitures"),
        .init(name: "Tesla", hint: "marque de voitures"),
        .init(name: "Toyota", hint: "marque de voitures")
    ]
}
