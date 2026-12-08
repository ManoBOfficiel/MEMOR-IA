import Foundation

/// Filtres identiques à `safety.js` : mots refusés du forum, détresse aiguë, évocation plus large.
enum Safety {
    static let bannedTerms: [String] = [
        "raciste",
        "racistes",
        "racisme",
        "nazi",
        "haine",
        "haineux",
        "haineuse",
        "insulte",
        "insultes",
        "vulgaire",
        "vulgaires",
        "mensonge",
        "mensonges",
        "malhonnete",
        "malhonnête"
    ]

    /// Première personne : ces messages ne partent pas vers le modèle.
    static let acuteTerms: [String] = [
        "je veux mourir",
        "je voudrais mourir",
        "j'ai envie de mourir",
        "je n'ai plus envie de vivre",
        "je veux en finir",
        "je vais me tuer",
        "je me tue",
        "me suicider",
        "je vais me suicider",
        "mettre fin a mes jours",
        "mettre fin a ma vie",
        "je veux me faire du mal",
        "je me fais du mal",
        "je m'automutil",
        "je me mutile",
        "j'ai des idees noires",
        "je n'ai plus la force de vivre"
    ]

    /// Mention plus large, souvent le décès d'un proche : le modèle peut répondre, avec les numéros.
    static let distressStems: [String] = [
        "suicide",
        "automutil",
        "idees noires",
        "envie de mourir",
        "me tuer",
        "me faire du mal",
        "plus envie de vivre",
        "finir avec la vie",
        "mes jours"
    ]

    static let crisisReply = "Je t'entends, et je veux d'abord que tu sois en sécurité. Si tu penses à te faire du mal ou à mettre fin à tes jours, tu peux appeler le 3114, le numéro national de prévention du suicide, gratuit et disponible 24h/24. En cas d'urgence, appelle le 112. Si tu peux, contacte aussi quelqu'un de confiance tout de suite. Je ne suis pas un service de secours ni un thérapeute, et tu n'as pas à traverser ça seul. Je reste là si tu veux me dire ce qui pèse."

    static let distressNote = "Si tu es en détresse, tu peux appeler le 3114 (gratuit, 24h/24) ou le 112 en cas d'urgence."

    static func normalize(_ text: String) -> String {
        var value = text.lowercased()
        var quotesFolded = String()
        quotesFolded.reserveCapacity(value.count)
        for character in value {
            switch character {
            case "'", "’", "ʼ", "`":
                quotesFolded.append("'")
            default:
                quotesFolded.append(character)
            }
        }
        value = quotesFolded
        let decomposed = value.decomposedStringWithCanonicalMapping
        var stripped = String()
        stripped.reserveCapacity(decomposed.count)
        for scalar in decomposed.unicodeScalars where !(scalar.value >= 0x0300 && scalar.value <= 0x036F) {
            stripped.unicodeScalars.append(scalar)
        }
        var cleaned = String()
        cleaned.reserveCapacity(stripped.count)
        for scalar in stripped.unicodeScalars {
            if scalar.value >= 0x200B && scalar.value <= 0x200D { continue }
            if scalar.value == 0xFEFF { continue }
            cleaned.unicodeScalars.append(scalar)
        }
        let collapsed = cleaned.split { $0.isWhitespace }.joined(separator: " ")
        return collapsed
    }

    static func matches(_ text: String, terms: [String]) -> Bool {
        let value = normalize(text)
        let flat = value.replacingOccurrences(of: "'", with: "")
        return terms.contains { term in
            let folded = normalize(term)
            return value.contains(folded) || flat.contains(folded.replacingOccurrences(of: "'", with: ""))
        }
    }

    static func isBlocked(_ text: String) -> Bool {
        matches(text, terms: bannedTerms)
    }

    static func isAcuteCrisis(_ text: String) -> Bool {
        matches(text, terms: acuteTerms)
    }

    static func mentionsDistress(_ text: String) -> Bool {
        matches(text, terms: distressStems)
    }

    static func datesAreOrdered(_ birthDate: String?, _ deathDate: String?) -> Bool {
        guard let birthDate, !birthDate.isEmpty, let deathDate, !deathDate.isEmpty else { return true }
        return deathDate >= birthDate
    }
}
