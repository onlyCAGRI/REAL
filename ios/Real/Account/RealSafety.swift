import SwiftUI

/// What a report or a block is about (MAC-HAZIRLIK 8b): something this account can see, never a bare uid lookup.
enum ReportTarget: Hashable {
    case boardItem(boardId: String, itemId: String)
    case boardInvite(inviteId: String)
    case card(shareId: String)
    case person(uid: String, boardId: String? = nil)

    var body: [String: Any] {
        switch self {
        case .boardItem(let b, let i): return ["kind": "BOARD_ITEM", "boardId": b, "itemId": i]
        case .boardInvite(let i): return ["kind": "BOARD_INVITE", "inviteId": i]
        case .card(let s): return ["kind": "CARD", "shareId": s]
        case .person(let uid, let b):
            var o: [String: Any] = ["kind": "PERSON", "uid": uid]
            if let b { o["boardId"] = b }
            return o
        }
    }

    /// The report sheet's line under its title; the name follows after " · " so it never takes a suffix.
    var subject: String {
        switch self {
        case .boardItem: return t("Panodaki içerik")
        case .boardInvite: return t("Pano daveti")
        case .card: return t("Gelen kart")
        case .person: return t("Kişi")
        }
    }
}

/// A report waiting for its sheet: the target and the name of whoever is behind it.
struct ReportRequest: Identifiable {
    let id = UUID()
    let target: ReportTarget
    let name: String
}

/// A block waiting for "Engellensin mi?": what it does here ([message]) and the target.
struct BlockRequest: Identifiable {
    let id = UUID()
    let target: ReportTarget
    let message: String
}

/// Reports, blocks and "who can reach me" (Guideline 1.2). Board content this phone reported is hidden here at once,
/// and so is everything someone this account blocked put on a board.
@Observable
final class RealSafety {
    static let shared = RealSafety()
    /// Where people write to REAL (Ayarlar → Yardım); the address the Terms and the data-rights page give too.
    static let contactEmail = "cagrigull@outlook.com"
    static let reasons: [(code: String, label: String)] = [
        ("HARASSMENT", "Taciz ya da zorbalık"), ("SEXUAL", "Müstehcen içerik"), ("HATE", "Nefret ya da şiddet"),
        ("SPAM", "Spam ya da dolandırıcılık"), ("OTHER", "Başka bir şey")
    ]
    private static let reportedKey = "real_reported_board_items"

    /// Board blocks reported from this phone.
    private(set) var reported: Set<String> = Set(UserDefaults.standard.stringArray(forKey: RealSafety.reportedKey) ?? [])
    /// People this account blocked (the /me "blocked" list); their board blocks are not drawn.
    var blockedUids: Set<String> = []

    func hide(itemId: String) {
        reported.insert(itemId)
        UserDefaults.standard.set(Array(reported), forKey: Self.reportedKey)
    }

    func hides(_ item: PanoItem) -> Bool {
        reported.contains(item.id) || item.authorUid.map { blockedUids.contains($0) } == true
    }

    struct Failure: LocalizedError { let errorDescription: String? }

    /// Sends a report; with [block] the person is blocked in the same step. Returns the blocked name, if any.
    /// [id] is made once per sheet, so sending again after a lost answer does not file a second report.
    @MainActor
    func report(_ target: ReportTarget, reason: String, note: String, block: Bool, id: String) async throws -> String? {
        guard RealAuth.shared.account != nil else { throw Failure(errorDescription: t("Şikayet için REAL hesabınla giriş yap.")) }
        var body = target.body
        body["id"] = id; body["reason"] = reason; body["block"] = block
        let note = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        if !note.isEmpty { body["note"] = note }
        do {
            let r = try await RealBackend.post("/api/connections/v1/reports", body, timeout: 30)
            if case .boardItem(_, let itemId) = target { hide(itemId: itemId) }
            let blocked = (r["blocked"] as? [String: Any]).map { ($0["name"] as? String) ?? "" }
            if blocked != nil { await RealConnections.shared.refresh() }
            return blocked
        } catch let f as RealBackend.Failure where f.code == "DAILY_REPORT_LIMIT" {
            throw Failure(errorDescription: t("Bugünkü şikayet sınırına ulaştın. Yarın tekrar dene."))
        } catch {
            throw Failure(errorDescription: t("Gönderilemedi. İnternet bağlantını kontrol et."))
        }
    }

    /// Blocks whoever is behind [target]; no connection is needed.
    @MainActor
    func block(_ target: ReportTarget) async throws {
        guard RealAuth.shared.account != nil else { throw Failure(errorDescription: t("Engellemek için REAL hesabınla giriş yap.")) }
        do { _ = try await RealBackend.post("/api/connections/v1/blocks", target.body, timeout: 30) }
        catch { throw Failure(errorDescription: t("Engellenemedi. İnternet bağlantını kontrol et.")) }
        await RealConnections.shared.refresh()
    }

    /// "Sadece Kişilerim ulaşsın": nil reads it, a value sets it. Returns the server's value.
    @MainActor
    func contactsOnly(_ value: Bool? = nil) async throws -> Bool {
        let r = try await RealBackend.post("/api/share/v1/profile", value.map { ["contactsOnly": $0] as [String: Any] } ?? [:], timeout: 20)
        return (r["contactsOnly"] as? Bool) ?? false
    }

    /// Kullanım Koşulları on the privacy site, in the app's language.
    static var termsURL: URL? {
        URL(string: "https://real-privacy-staging.realapp.workers.dev/terms?lang=" + (I18n.isEnglish ? "en" : "tr"))
    }
}
