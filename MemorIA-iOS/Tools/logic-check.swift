import Foundation

@main
enum LogicCheck {
    static func main() {
        var failures: [String] = []
        func check(_ condition: Bool, _ message: String) {
            if !condition { failures.append(message) }
        }

        check(Safety.isBlocked("Un message haineux"), "haineux")
        check(Safety.isBlocked("MALHONNÊTE"), "MALHONNÊTE")
        check(!Safety.isBlocked("Je t'aime maman"), "maman")
        check(!Safety.isBlocked("hommage"), "hommage")
        check(Safety.bannedTerms.contains("raciste"), "liste raciste")
        check(Safety.bannedTerms.contains("malhonnête"), "liste malhonnête")

        check(Safety.isAcuteCrisis("Je veux mourir"), "je veux mourir")
        check(Safety.isAcuteCrisis("j’ai envie de mourir"), "apostrophe courbe")
        check(Safety.isAcuteCrisis("je vais me suicider"), "suicider")
        check(!Safety.isAcuteCrisis("Depuis son suicide, la maison est vide"), "récit suicide")
        check(Safety.mentionsDistress("Depuis son suicide, la maison est vide"), "détresse suicide")
        check(!Safety.isAcuteCrisis("Depuis sa mort, je me sens perdu"), "mort")
        check(!Safety.mentionsDistress("Depuis sa mort, je me sens perdu"), "mort détresse")
        check(Safety.crisisReply.contains("3114"), "3114")
        check(Safety.crisisReply.contains("112"), "112")
        check(Safety.distressNote.contains("3114"), "note")
        check(Safety.datesAreOrdered("1940-01-02", "2020-05-01"), "dates ok")
        check(!Safety.datesAreOrdered("2020-05-01", "1940-01-02"), "dates inversées")
        check(Safety.datesAreOrdered("", "2020-05-01"), "naissance vide")
        check(Safety.datesAreOrdered("1940-01-02", ""), "décès vide")
        check(French.formatDay("1940-01-02").contains("1940"), "jour")
        check(French.formatDay("1940-01-02").contains("janvier"), "mois")

        check(AppConfig.status(url: "", key: "") == .empty, "config vide")
        check(AppConfig.status(url: "https://abc.supabase.co", key: "") == .invalid, "clé vide")
        check(AppConfig.status(url: "http://exemple.test", key: String(repeating: "x", count: 30)) == .invalid, "http")
        let header = b64(#"{"alg":"HS256","typ":"JWT"}"#)
        let service = b64(#"{"role":"service_role"}"#)
        let anon = b64(#"{"role":"anon"}"#)
        check(AppConfig.status(url: "https://abc.supabase.co", key: "\(header).\(service).sig") == .serviceRole, "jwt service")
        check(AppConfig.status(url: "https://abc.supabase.co", key: "\(header).\(anon).signature-long") == .ok, "jwt anon")
        check(AppConfig.status(url: "http://127.0.0.1:54321", key: "sb_publishable_exemple_1234567890") == .ok, "local")
        check(AppConfig.status(url: "https://abc.supabase.co", key: "sb_secret_ne_pas_mettre_ici") == .serviceRole, "sb_secret")

        if failures.isEmpty {
            print("logic-check ok")
        } else {
            for failure in failures { print("échec: \(failure)") }
            exit(1)
        }
    }

    private static func b64(_ json: String) -> String {
        Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
