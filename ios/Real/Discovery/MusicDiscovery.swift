import SwiftUI
import AVFoundation

/// MusicDiscovery.kt: Apple Music top songs per genre and country (no account, no key; covers, 30 s previews).
struct MusicGenre: Hashable, Identifiable {
    let key: String, label: String, itunesId: Int
    var id: String { key }
    static let all: [MusicGenre] = [
        .init(key: "pop", label: "Pop", itunesId: 14), .init(key: "rock", label: "Rock", itunesId: 21),
        .init(key: "hiphop", label: "Hip-Hop / Rap", itunesId: 18), .init(key: "electronic", label: "Elektronik", itunesId: 7),
        .init(key: "dance", label: "Dans / House", itunesId: 17), .init(key: "alternative", label: "Alternatif", itunesId: 20),
        .init(key: "rnb", label: "R&B / Soul", itunesId: 15), .init(key: "jazz", label: "Caz", itunesId: 11),
        .init(key: "classical", label: "Klasik", itunesId: 5), .init(key: "soundtrack", label: "Film Müzikleri", itunesId: 16),
        .init(key: "metal", label: "Metal", itunesId: 1153), .init(key: "latin", label: "Latin", itunesId: 12),
        .init(key: "folk", label: "Folk", itunesId: 10), .init(key: "reggae", label: "Reggae", itunesId: 24),
        .init(key: "blues", label: "Blues", itunesId: 2), .init(key: "country", label: "Country", itunesId: 6),
    ]
    static func of(_ key: String) -> MusicGenre? { all.first { $0.key == key } }
}

/// "Nasıl hissettirsin?": a mood is a mix of genres.
struct MusicMood: Hashable, Identifiable {
    let key: String, label: String, genres: [String]
    var id: String { key }
    static let all: [MusicMood] = [
        .init(key: "energetic", label: "Enerjik", genres: ["dance", "electronic", "hiphop", "pop"]),
        .init(key: "calm", label: "Sakin", genres: ["jazz", "classical", "rnb", "soundtrack"]),
        .init(key: "focus", label: "Odak", genres: ["classical", "soundtrack", "electronic"]),
        .init(key: "sad", label: "Hüzünlü", genres: ["alternative", "rnb", "blues", "folk"]),
        .init(key: "party", label: "Parti", genres: ["dance", "pop", "latin", "hiphop"]),
    ]
}

/// Selection key of "Sana özel" (only offered with Apple Music connected).
let MusicPersonalKey = "personal_apple"

struct MusicCard: Codable, Hashable, Identifiable {
    var music: MusicBlock
    var genre: String
    /// Release year when known (artist songs, charts); used for "Dönem".
    var year: Int? = nil
    var id: String { "iTunes:\(music.providerTrackId ?? music.providerUrl)" }
}

/// Local, per device. Right swipe saves to "Müzik listem", left passes; passed and saved songs never come back.
/// "Hangi dilde?" (MusicDiscovery.kt): Apple does not say what language a song is in, so a language is read from its
/// country's lists: a song stays when its title or artist is written that way, its artist is known to sing in it, or its
/// artist is not one of the American list's (those are the global hits every country's list carries). Mostly right, not
/// perfect. The order follows how much is listened to in each language, Korean and Japanese last by choice.
enum MusicLanguage: String, CaseIterable, Sendable {
    case english = "lang_en", spanish = "lang_es", german = "lang_de", portuguese = "lang_pt", french = "lang_fr",
         italian = "lang_it", turkish = "lang_tr", korean = "lang_ko", japanese = "lang_ja"

    private var info: (label: String, code: String, storefront: String, marks: String?, artists: [String]) {
        switch self {
        case .english: return ("İngilizce", "en", "us", nil, [])
        case .spanish: return ("İspanyolca", "es", "es", "[ñ¿¡áíóú]", ["Bad Bunny", "Karol G", "J Balvin", "Rosalía", "Shakira",
            "Peso Pluma", "Feid", "Rauw Alejandro", "Ozuna", "Daddy Yankee", "Maluma", "Enrique Iglesias"])
        case .german: return ("Almanca", "de", "de", "[äöüß]", ["Apache 207", "Nina Chuba", "Rammstein", "Peter Fox", "Luciano", "Herbert Grönemeyer"])
        case .portuguese: return ("Portekizce", "pt", "br", "[ãõçáâêó]", ["Anitta", "Ludmilla", "Marília Mendonça", "Jorge & Mateus", "Henrique & Juliano"])
        case .french: return ("Fransızca", "fr", "fr", "[àâçéèêëîïôùûœ]", ["Aya Nakamura", "Stromae", "Jul", "Ninho", "Indila", "Gims", "Angèle", "Édith Piaf"])
        case .italian: return ("İtalyanca", "it", "it", "[àèìòù]", ["Laura Pausini", "Eros Ramazzotti", "Annalisa", "Sfera Ebbasta", "Andrea Bocelli"])
        case .turkish: return ("Türkçe", "tr", "tr", "[şğıİ]", ["Tarkan", "Sezen Aksu", "Mabel Matiz", "Hadise", "Edis", "Duman", "maNga", "Teoman",
            "Barış Manço", "Cem Karaca", "Ezhel", "UZI", "Lvbel C5", "BLOK3", "Ceza", "Sagopa Kajmer", "Ben Fero", "Adamlar", "Neşet Ertaş"])
        case .korean: return ("Korece", "ko", "kr", #"[\u1100-\u11FF\u3130-\u318F\uAC00-\uD7A3]"#, ["BTS", "EXO", "BLACKPINK", "TWICE", "Stray Kids",
            "SEVENTEEN", "NewJeans", "aespa", "IVE", "LE SSERAFIM", "ATEEZ", "ENHYPEN", "TOMORROW X TOGETHER", "NCT 127", "NCT DREAM", "Red Velvet",
            "ITZY", "(G)I-DLE", "BIGBANG", "IU", "PSY", "Jung Kook", "Jimin", "RM", "SUGA", "j-hope", "JENNIE", "LISA", "ROSÉ", "TAEYEON", "SHINee"])
        case .japanese: return ("Japonca", "ja", "jp", #"[\u3040-\u30FF\u4E00-\u9FFF]"#, ["YOASOBI", "Kenshi Yonezu", "Ado", "Fujii Kaze", "King Gnu",
            "Official HIGE DANdism", "Mrs. GREEN APPLE", "Hikaru Utada", "ONE OK ROCK", "BABYMETAL"])
        }
    }

    var label: String { info.label }
    var storefront: String { info.storefront }

    func belongs(_ card: MusicCard, global: Set<String>) -> Bool {
        let artist = card.music.artist, text = "\(card.music.title) \(artist)"
        if self == .english {
            return text.range(of: #"[ñ¿¡şğıİ\u0400-\u04FF\u0600-\u06FF\u1100-\u11FF\u3040-\u30FF\u3130-\u318F\u4E00-\u9FFF\uAC00-\uD7A3]"#, options: .regularExpression) == nil
        }
        if let marks = info.marks, text.range(of: marks, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        let names = Self.artistNames(artist), known = Set(info.artists.map { $0.lowercased() })
        return names.contains { known.contains($0) } || !names.contains { global.contains($0) }
    }

    static func artistNames(_ artist: String) -> [String] {
        artist.replacingOccurrences(of: #"\s*(,|&|\sfeat\.?\s|\sft\.?\s)\s*"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
    }

    static func of(_ selection: Set<String>) -> [MusicLanguage] { allCases.filter { selection.contains($0.rawValue) } }

    /// The list's order with the phone's own language first, whatever language the app is in.
    static func ordered() -> [MusicLanguage] {
        let phone = String((Locale.preferredLanguages.first ?? "").prefix(2)).lowercased()
        return allCases.filter { $0.info.code == phone } + allCases.filter { $0.info.code != phone }
    }
}

@MainActor
@Observable
final class MusicDiscoveryStore {
    static let shared = MusicDiscoveryStore()
    struct Snapshot: Codable {
        var selection: [String] = []
        var cards: [MusicCard] = []
        var list: [MusicCard] = []
        var excluded: [String] = []
    }
    enum Action { case save, skip, keep, remove }

    private(set) var snapshot: Snapshot

    private init() {
        snapshot = (UserDefaults.standard.data(forKey: "real_music_discovery")).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) } ?? Snapshot()
    }

    private func set(_ s: Snapshot) {
        var s = s
        s.cards = Array(s.cards.prefix(120)); s.list = Array(s.list.suffix(500)); s.excluded = Array(s.excluded.suffix(3000))
        snapshot = s
        if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: "real_music_discovery") }
    }

    func genres(_ selection: Set<String>) -> [MusicGenre] {
        var keys = selection.compactMap { MusicGenre.of($0)?.key }
        for m in MusicMood.all where selection.contains(m.key) { keys += m.genres }
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }.compactMap(MusicGenre.of)
    }

    /// Settings "Önerileri sıfırla": passed songs can come back and the deck starts over; "Müzik listem" stays.
    func resetSeen() {
        var s = snapshot
        s.cards = []; s.excluded = []
        set(s)
        MusicSources.clearCaches()
    }

    func fetch(_ selection: Set<String>) async throws {
        let list = Array((genres(selection).isEmpty ? [MusicGenre.all[0]] : genres(selection)).prefix(6))
        let era = MusicEra.of(selection)
        let languages = MusicLanguage.of(selection)
        let country = MusicStorefront.code.lowercased()
        let known = Set(snapshot.excluded + snapshot.list.map(\.id) + snapshot.cards.map(\.id))
        let budget = MusicLookupBudget(12)
        var perGenre: [[MusicCard]] = []
        await withTaskGroup(of: (Int, [MusicCard]).self) { group in
            // The country's chart and the US chart woven in, plus songs of the genre's artists (MusicSources); an
            // older era is built from its artists alone (the weekly charts only fit today's music).
            let withCharts = era == nil || era == .now
            for (i, g) in list.enumerated() {
                group.addTask {
                    // Apple Music charts + Apple's own playlists through the REAL Worker (explicit originals too); the
                    // iTunes charts + artist songs below only when the Worker fails.
                    let songs = await (languages.isEmpty ? Self.appleMusic(country, g, era) : Self.languageSongs(languages, g, era))
                    let apple = songs.filter { !known.contains($0.id) && MusicSources.inEra($0, era) }
                    // With a language chosen the fallback below would bring this country's songs instead.
                    if !apple.isEmpty || !languages.isEmpty { return (i, Self.windows(apple)) }
                    async let local = Self.chart(country, g, when: withCharts)
                    async let us = Self.chart("us", g, when: withCharts && country != "us")
                    async let seeds = MusicSources.seedSongs(country: country, genre: g, known: known, budget: budget, era: era)
                    let charts = Self.windows(Self.interleave(await local, await us).filter { !known.contains($0.id) && MusicSources.inEra($0, era) })
                    return (i, MusicSources.weave(await seeds, charts))
                }
            }
            var results = Array(repeating: [MusicCard](), count: list.count)
            for await (i, cards) in group { results[i] = cards }
            perGenre = results
        }
        // "Sana özel" (Apple Music connected): Apple's picks for the person within the genres, one more list.
        var personal: [MusicCard] = []
        if selection.contains(MusicPersonalKey), AppleMusicAccount.shared.isConnected {
            personal = Self.workerCards(await AppleMusicAccount.shared.personalSongs(genreIds: list.map(\.itunesId)), list[0].key)
                .filter { !known.contains($0.id) && MusicSources.inEra($0, era) }
        }
        if perGenre.allSatisfy(\.isEmpty) && personal.isEmpty { throw BookError.message(t("Müzik listeleri alınamadı. Bağlantını kontrol edip yeniden dene.")) }
        var queues: [[MusicCard]] = ([personal] + perGenre).map { $0.filter { !known.contains($0.id) } }
        var fresh: [MusicCard] = []
        var seen = Set<String>()
        while fresh.count < 40, queues.contains(where: { !$0.isEmpty }) {
            for i in queues.indices where !queues[i].isEmpty {
                let next = queues[i].removeFirst()
                if seen.insert(next.id).inserted { fresh.append(next) }
            }
        }
        guard !fresh.isEmpty else {
            throw BookError.message(era != nil ? t("Bu dönemde yeni şarkı bulunamadı. Biraz sonra tekrar dene ya da başka bir tür seç.")
                                    : t("Bu seçimlerde yeni şarkı kalmadı. Başka bir tür dene."))
        }
        var s = snapshot
        let same = Set(s.selection) == selection
        s.selection = Array(selection)
        s.cards = (same ? s.cards : []) + fresh
        set(s)
    }

    func act(_ card: MusicCard, _ action: Action) {
        guard AppUpdateGate.writable() else { return }
        var s = snapshot
        if (action == .save || action == .skip) && s.cards.contains(where: { $0.id == card.id }) {
            swiped.append((card, s)); if swiped.count > 10 { swiped.removeFirst() }
        }
        let rest = s.cards.filter { $0.id != card.id }
        switch action {
        case .save:
            // Apple Music connected: a saved song also goes to the person's library (best effort).
            if AppleMusicAccount.shared.isConnected, let id = card.music.providerTrackId {
                Task { await AppleMusicAccount.shared.addToLibrary(id) }
            }
            s.cards = rest; s.list = s.list.filter { $0.id != card.id } + [card]; if !s.excluded.contains(card.id) { s.excluded.append(card.id) }
        case .skip: s.cards = rest; if !s.excluded.contains(card.id) { s.excluded.append(card.id) }
        case .keep: s.list = s.list.filter { $0.id != card.id } + [card]
        case .remove: s.list = s.list.filter { $0.id != card.id }
        }
        set(s)
    }

    /// Songs swiped off the deck, newest last (shaking the phone brings the last one back).
    @ObservationIgnored private var swiped: [(MusicCard, Snapshot)] = []

    /// Shake: the last swiped song is back on top, and out of the list / passed songs again (only what that swipe did).
    @discardableResult
    func undo() -> Bool {
        guard let (card, before) = swiped.popLast() else { return false }
        var s = snapshot
        s.cards = [card] + s.cards.filter { $0.id != card.id }
        if !before.list.contains(where: { $0.id == card.id }) { s.list = s.list.filter { $0.id != card.id } }
        if !before.excluded.contains(card.id) { s.excluded = s.excluded.filter { $0 != card.id } }
        set(s)
        return true
    }

    /// Up to 250 songs of the genre (and era) from the Worker's /api/music-discover, cached there for 12 hours.
    nonisolated static func appleMusic(_ country: String, _ genre: MusicGenre, _ era: MusicEra?) async -> [MusicCard] {
        var body: [String: Any] = ["storefront": country, "genre": genre.itunesId]
        if let era { body["era"] = era.rawValue }
        guard let json = try? await RealBackend.post("/api/music-discover", body, timeout: 20) else { return [] }
        return workerCards((json["songs"] as? [[String: Any]]) ?? [], genre.key)
    }

    /// The Worker's song objects (music-discover, music-me) as deck cards.
    /// The genre's songs in each chosen language, taken in turn. One language failing leaves the others.
    nonisolated static func languageSongs(_ languages: [MusicLanguage], _ genre: MusicGenre, _ era: MusicEra?) async -> [MusicCard] {
        let onlyEnglish = languages.allSatisfy { $0 == .english }
        let hits: [MusicCard] = onlyEnglish ? [] : await Self.appleMusic("us", genre, era)
        let global = Set(hits.flatMap { MusicLanguage.artistNames($0.music.artist) })
        var lists = Array(repeating: [MusicCard](), count: languages.count)
        await withTaskGroup(of: (Int, [MusicCard]).self) { group in
            for (i, language) in languages.enumerated() {
                group.addTask { (i, await Self.appleMusic(language.storefront, genre, era).filter { language.belongs($0, global: global) }) }
            }
            for await (i, cards) in group { lists[i] = cards }
        }
        return lists.reduce([MusicCard]()) { $0.isEmpty ? $1 : Self.interleave($0, $1) }
    }

    nonisolated static func workerCards(_ songs: [[String: Any]], _ genreKey: String) -> [MusicCard] {
        func https(_ v: Any?) -> String? { (v as? String).flatMap { $0.hasPrefix("https://") ? $0 : nil } }
        return songs.compactMap { o in
            guard let title = o["title"] as? String, !title.isEmpty, let link = https(o["providerUrl"]) else { return nil }
            let preview = https(o["previewUrl"])
            let music = MusicBlock(title: title, artist: (o["artist"] as? String) ?? "", album: o["album"] as? String,
                                   artworkUrl: https(o["artworkUrl"]), provider: "iTunes", providerTrackId: o["providerTrackId"] as? String,
                                   providerUrl: link, previewUrl: preview, previewDurationMillis: preview != nil ? 30_000 : nil,
                                   explicit: (o["explicit"] as? Bool) == true ? true : nil)
            return MusicCard(music: music, genre: genreKey, year: (o["year"] as? Int).flatMap { $0 > 0 ? $0 : nil })
        }
    }

    /// Apple's ranking (most played first) kept, only mixed inside windows of six; previews first in a window.
    nonisolated static func windows(_ list: [MusicCard]) -> [MusicCard] {
        stride(from: 0, to: list.count, by: 6).flatMap { start in
            list[start..<min(start + 6, list.count)].shuffled().sorted { ($0.music.previewUrl != nil ? 0 : 1) < ($1.music.previewUrl != nil ? 0 : 1) }
        }
    }

    nonisolated static func chart(_ country: String, _ genre: MusicGenre, when: Bool) async -> [MusicCard] {
        when ? await chart(country, genre) : []
    }

    nonisolated static func interleave(_ a: [MusicCard], _ b: [MusicCard]) -> [MusicCard] {
        var seen = Set<String>(), out: [MusicCard] = []
        for i in 0..<max(a.count, b.count) {
            if i < a.count, seen.insert(a[i].id).inserted { out.append(a[i]) }
            if i < b.count, seen.insert(b[i].id).inserted { out.append(b[i]) }
        }
        return out
    }

    /// Apple Music top songs of one genre in one country (iTunes RSS).
    nonisolated static func chart(_ country: String, _ genre: MusicGenre) async -> [MusicCard] {
        guard let url = URL(string: "https://itunes.apple.com/\(country)/rss/topsongs/limit=100/genre=\(genre.itunesId)/json"),
              let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let feed = json["feed"] as? [String: Any] else { return [] }
        let entries = (feed["entry"] as? [[String: Any]]) ?? ((feed["entry"] as? [String: Any]).map { [$0] } ?? [])
        func label(_ o: Any?, _ k: String) -> String? { ((o as? [String: Any])?[k] as? [String: Any])?["label"] as? String }
        return entries.compactMap { e in
            guard let title = label(e, "im:name") else { return nil }
            let id = ((e["id"] as? [String: Any])?["attributes"] as? [String: Any])?["im:id"] as? String
            let links = (e["link"] as? [[String: Any]]) ?? ((e["link"] as? [String: Any]).map { [$0] } ?? [])
            var page: String?, preview: String?
            for l in links {
                guard let a = l["attributes"] as? [String: Any], let href = a["href"] as? String, href.hasPrefix("https://") else { continue }
                if (a["im:assetType"] as? String) == "preview" || ((a["type"] as? String) ?? "").hasPrefix("audio") { preview = href }
                else if (a["type"] as? String) == "text/html" { page = href }
            }
            guard let page else { return nil }
            let art = ((e["im:image"] as? [[String: Any]])?.last?["label"] as? String)?
                .replacingOccurrences(of: #"/\d+x\d+bb\."#, with: "/600x600bb.", options: .regularExpression)
            let album = label(e["im:collection"], "im:name")
            return MusicCard(music: MusicBlock(title: String(title.prefix(300)), artist: label(e, "im:artist") ?? "", album: album,
                                               artworkUrl: art, provider: "iTunes", providerTrackId: id, providerUrl: page,
                                               previewUrl: preview, previewDurationMillis: preview == nil ? nil : 30_000), genre: genre.key,
                             year: label(e, "im:releaseDate").flatMap { Int($0.prefix(4)) })
        }
    }
}

/// Müzik keşfi: genres / a mood → a deck of song covers. The top song's preview plays (tap pauses), the cover's own
/// colours behind the deck pulse softly. Right = Müzik listem · left = pass · up = open in your music app.
struct MusicDiscoveryScreen: View {
    var startInList = false
    let onClose: () -> Void
    @Environment(ReminderStore.self) private var store
    @State private var music = MusicDiscoveryStore.shared
    @State private var list = false
    @State private var selection: Set<String> = []
    @State private var deck = false
    @State private var pickerStep = 0
    @State private var loading = false
    @State private var error: String?
    @State private var dragOffset: CGSize = .zero

    private var cards: [MusicCard] { list ? music.snapshot.list : music.snapshot.cards }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            if deck || list { deckPage } else { filterPage }
        }
        // Shaking the phone brings the last swiped song back on top.
        .onShake { if deck && !list && music.undo() { error = nil } }
        .onAppear {
            // "Nasıl hissettirsin" is gone; old mood keys are dropped.
            selection = Set(music.snapshot.selection.filter { k in !MusicMood.all.contains { $0.key == k } })
            if startInList { list = true }
        }
        // Apple Music connected: "Müzik listem" is copied to the "REAL" playlist once.
        .task { await AppleMusicAccount.shared.copyListOnce(music.snapshot.list.compactMap(\.music.providerTrackId)) }
        .edgeSwipeBack { back() }
    }

    private func back() {
        // Inside the picker: the previous question. From the deck: straight back to Yaşam (the picker was done).
        if !deck && !list && pickerStep > 0 { withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.32)) { pickerStep -= 1 }; return }
        if startInList || deck || !list { onClose() } else { withAnimation(.easeOut(duration: 0.25)) { deck = false; list = false } }
    }

    private var filterPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            YasamDiscoveryHero(title: t("Ne dinlesek"), tone: YasamPart.listen.glow, subtitle: t("Birlikte uyanlar önce gelir."), onBack: back)
            if let error { errorLine(error) }
            // One question at a time: 2 genres at most, then up to 2 languages ("Tümü" = no filter), then (optional) one era;
            // "Hepsi" = every era; then, with Apple Music connected, (optional) "Sana özel".
            let allEras = "era_all", noPersonal = "personal_none", allLanguages = "lang_all"
            let linked = AppleMusicAccount.shared.isConnected
            DiscoveryStepper(steps: [
                DiscoveryStep(title: t("Hangi türde müzik?"), subtitle: t("En fazla 2 tür"), max: 2, optional: false,
                              groups: [(nil, MusicGenre.all.map { StepOption(key: $0.key, label: t($0.label)) })]),
                DiscoveryStep(title: t("Hangi dilde?"), subtitle: t("En fazla 2 dil"), max: 2, optional: true,
                              groups: [(nil, [StepOption(key: allLanguages, label: "Tümü")] + MusicLanguage.ordered().map { StepOption(key: $0.rawValue, label: $0.label) })],
                              clearKey: allLanguages),
                DiscoveryStep(title: t("Hangi dönemden?"), subtitle: MusicLanguage.of(selection).isEmpty ? t("İstersen bir dönem · Apple Music {0} listeleri", MusicStorefront.name) : t("İstersen bir dönem"), max: 1, optional: true,
                              groups: [(nil, [StepOption(key: allEras, label: t("Hepsi"))] + MusicEra.allCases.map { StepOption(key: $0.rawValue, label: $0.label) })]),
            ] + (linked ? [
                DiscoveryStep(title: t("Sana özel de olsun mu?"), subtitle: t("Apple Music'te dinlediklerine göre seçilenler karışır"), max: 1, optional: true,
                              groups: [(nil, [StepOption(key: noPersonal, label: "Hayır"), StepOption(key: MusicPersonalKey, label: "Evet, sana özel")])]),
            ] : []), selection: Binding(
                get: {
                    var s = MusicEra.of(selection) == nil ? selection.union([allEras]) : selection
                    if MusicLanguage.of(s).isEmpty { s.insert(allLanguages) }
                    return linked && !s.contains(MusicPersonalKey) ? s.union([noPersonal]) : s
                },
                set: { next in
                    // "Tümü" only arrives beside a language when it was tapped: it clears them.
                    let tappedAll = next.contains(allLanguages) && !MusicLanguage.of(selection).isEmpty
                    let kept = tappedAll ? next.subtracting(MusicLanguage.of(next).map(\.rawValue)) : next
                    selection = kept.subtracting([allEras, noPersonal, allLanguages])
                }),
                accent: musicTone, loading: loading, enabled: true, doneLabel: t("şarkıları getir"), step: $pickerStep,
                rare: { chosen, key in DiscoveryRarePairs.rare(DiscoveryRarePairs.music, chosen, key) },
                onDone: fetch)
        }
    }

    private func chip(_ key: String, _ label: String) -> some View {
        let on = selection.contains(key)
        let genreCount = selection.filter { MusicGenre.of($0) != nil }.count
        return DiscoveryChip(label: label, selected: on, enabled: !loading && (on || genreCount < 6), accent: musicTone) {
            if on { selection.remove(key) } else { selection.insert(key) }
        }
    }

    private func fetch() {
        guard !loading else { return }
        // The swipe deck is Pro, like film and game discovery (some songs come straight from iTunes, so the
        // server's check alone would not cover it).
        ProAccess.shared.perform(.musicDiscovery) { startFetch() }
    }

    private func startFetch() {
        guard !loading else { return }
        loading = true; error = nil
        Task {
            do { try await music.fetch(selection); withAnimation(.easeOut(duration: 0.3)) { deck = true } }
            catch let e { error = e.localizedDescription }
            loading = false
        }
    }

    private func errorLine(_ text: String) -> some View {
        Text(text).font(RealFont.inter(13)).foregroundStyle(Color(argb: 0xFFE6BCB1))
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 10)
    }

    private var deckPage: some View {
        ZStack(alignment: .top) {
            PosterAmbient(url: cards.first?.music.artworkUrl)
            SwipeEdgeGlow(offset: dragOffset, listMode: list, upColor: musicTone).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack { BackCircle(action: back); Spacer() }.padding(.horizontal, 20).padding(.vertical, 10)
                DiscoveryHeadline(text: list ? t("MÜZİK LİSTEM") : t("SANA GÖRE"), small: list).padding(.top, 2).padding(.bottom, 6)
                if !cards.isEmpty {
                    MusicDeck(cards: cards, list: list, offset: $dragOffset, onDecision: { music.act($0, $1) },
                              onAdd: addToReal)
                        .padding(.horizontal, 14)
                } else {
                    VStack(spacing: 16) {
                        Text(list ? t("Müzik listen henüz boş. Sağa kaydırdığın şarkılar buraya gelir.") : (loading ? t("Şarkılar hazırlanıyor…") : t("Bu destenin sonuna geldin.")))
                            .font(RealFont.inter(15)).foregroundStyle(.white).multilineTextAlignment(.center)
                        if !list && !loading { DiscoveryChip(label: t("Daha fazla getir"), selected: false, enabled: true, accent: musicTone) { fetch() } }
                    }
                    .padding(.top, 36).padding(.horizontal, 24)
                    Spacer()
                }
                if let error { errorLine(error) }
            }
            if !cards.isEmpty {
                if list { SwipeTutorial(kind: "music_list", rightLabel: t("Kaldır"), leftLabel: t("Sona at"), upLabel: t("Uygulamada aç")) }
                else { SwipeTutorial(kind: "music", rightLabel: t("Kaydet"), leftLabel: t("Geç"), upLabel: t("Uygulamada aç")) }
            }
        }
        .onChange(of: cards.count, initial: true) { _, count in
            if deck && !list && !loading && error == nil && count <= 3 && !music.snapshot.selection.isEmpty { selection = Set(music.snapshot.selection); fetch() }
        }
    }

    private func addToReal(_ m: MusicBlock) {
        if store.reminders.contains(where: { $0.musicBlocks.contains { $0.providerUrl == m.providerUrl } }) { RealToast.shared.show(t("Bu şarkı zaten bir kartta")); return }
        _ = store.addReminder(text: [m.title, m.artist].filter { !$0.isEmpty }.joined(separator: " – ")) { r in r.musicBlocks = [m]; r.sendImmediateNotification = false }
        RealToast.shared.show(t("REAL'e eklendi"))
    }
}

private struct MusicDeck: View {
    let cards: [MusicCard]
    let list: Bool
    @Binding var offset: CGSize
    let onDecision: (MusicCard, MusicDiscoveryStore.Action) -> Void
    let onAdd: (MusicBlock) -> Void

    @State private var busy = false
    @State private var paused = false
    @State private var player: AVPlayer?
    @State private var playingId: String?
    /// Next previews already loading, so a swipe starts the sound at once.
    @State private var prepared: [String: AVPlayer] = [:]
    @State private var beats: BeatTrack?
    /// The covers behind wait until the front one is on screen.
    @State private var frontReady = false
    @Environment(\.scenePhase) private var scenePhase
    private let threshold: CGFloat = 85

    var body: some View {
        GeometryReader { geo in
            // Same place as the film / game dock: the button sits at the bottom, the cover centred above it.
            let avail = max(1, geo.size.height - 34 - 76)
            let side = min(geo.size.width * 0.96, avail)
            let top = max(0, (avail - side) / 2)
            let visible = Array(cards.prefix(4))
            ZStack(alignment: .top) {
                // PosterEdgeGlow.kt: the cover's own colours behind the deck, growing with the song's bass.
                PosterEdgeGlow(url: cards.first?.music.artworkUrl, playing: playingId != nil,
                               pulse: { Double(beats?.level(player?.positionMillis ?? 0) ?? 0.16) * 0.45 })
                    .frame(width: geo.size.width + 28, height: side)
                    .frame(width: geo.size.width)
                    .offset(y: top)
                ForEach(Array(visible.enumerated()).reversed(), id: \.element.id) { depth, item in
                    cover(item, depth: depth, side: side).offset(y: top)
                }
                bar.offset(y: avail + 12)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 34)
        }
        .background {
            MusicSmoke(previewUrl: cards.first?.music.previewUrl,
                       artworkUrl: cards.first?.music.artworkUrl?.replacingOccurrences(of: "100x100bb", with: "600x600bb"),
                       fallback: Color(argb: 0xFF2D6FD6), active: playingId != nil, strength: 1.25) { player?.positionMillis ?? 0 }
        }
        .task(id: "\(cards.first?.id ?? "")|\(paused)|\(scenePhase == .active)|\(busy)") { await play() }
        .task(id: cards.first?.music.previewUrl) {
            beats = nil
            guard let url = cards.first?.music.previewUrl else { return }
            beats = await MusicBeats.shared.track(url)
        }
        // While one song plays, the next ones' smoke is readied, so a swipe finds it waiting.
        .task(id: cards.prefix(10).map(\.id).joined(separator: "|")) {
            MusicBeats.shared.prepare(cards.prefix(10).compactMap { $0.music.previewUrl })
        }
        .task(id: cards.first?.music.artworkUrl) {
            if !frontReady, let s = cards.first?.music.artworkUrl { _ = await PosterImageCache.load(s) }
            frontReady = true
            // The next covers are fetched ahead so a swipe never shows an empty cover.
            let next = cards.dropFirst().prefix(6).compactMap { $0.music.artworkUrl.flatMap(URL.init(string:)) }
            Task { for u in next { _ = try? await URLSession.shared.data(from: u) } }
        }
        .onDisappear { stop() }
    }

    private func play() async {
        stop()
        guard let first = cards.first, !paused, !busy, scenePhase == .active,
              let s = first.music.previewUrl, let url = URL(string: s) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        let p = prepared[first.id] ?? AVPlayer(url: url)
        await p.seek(to: .zero)
        p.play()
        prepareNext()
        player = p
        playingId = first.id
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { _ in
            p.seek(to: .zero); p.play()
        }
    }

    private func stop() { player?.pause(); player = nil; playingId = nil }

    /// Keeps players for the next three previews; the rest are dropped.
    private func prepareNext() {
        let next = cards.dropFirst().prefix(3)
        var keep: [String: AVPlayer] = [:]
        for c in next {
            guard let s = c.music.previewUrl, let u = URL(string: s) else { continue }
            let p = prepared[c.id] ?? AVPlayer(url: u)
            p.automaticallyWaitsToMinimizeStalling = false
            keep[c.id] = p
        }
        prepared = keep
    }

    private func cover(_ item: MusicCard, depth: Int, side: CGFloat) -> some View {
        let d = CGFloat(depth)
        let front = depth == 0
        return ZStack(alignment: .bottomLeading) {
            MusicArtwork(url: front || frontReady ? item.music.artworkUrl : nil)
            if front {
                LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.music.title).font(RealFont.inter(22, .bold)).foregroundStyle(.white).lineLimit(2)
                    Text(item.music.artist).font(RealFont.inter(15)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
                .padding(18)
            }
        }
        .frame(width: side, height: side)
        .overlay(alignment: .topTrailing) { if front { MusicSourceLogo(provider: musicOpensIn(item.music), size: 20).padding(14) } }
        .overlay(alignment: .topLeading) {
            if front && item.music.previewUrl == nil {
                Text(t("Önizleme yok")).font(RealFont.inter(11)).foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(.black.opacity(0.7))).padding(14)
            }
        }
        .overlay { if front && paused && item.music.previewUrl != nil { RealSymbol("play.fill", size: 40).foregroundStyle(.white.opacity(0.9)) } }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .scaleEffect(1 - d * 0.045)
        .offset(y: -d * (10 + 0.045 * side / 2))
        .opacity(1 - Double(d) * 0.1)
        .offset(front ? offset : .zero)
        .rotationEffect(.degrees(front ? Double(max(-24, min(24, offset.width / threshold * 7))) : 0))
        .zIndex(Double(10 - depth))
        .animation(.spring(response: 0.42, dampingFraction: 0.85), value: depth)
        .gesture(drag(item), including: front ? .all : .subviews)
        .onTapGesture { if front && !busy { paused.toggle() } }
    }

    private func drag(_ item: MusicCard) -> some Gesture {
        DragGesture()
            .onChanged { v in if !busy { offset = v.translation } }
            .onEnded { _ in
                guard !busy else { return }
                if -offset.height > threshold && -offset.height > abs(offset.width) {
                    withAnimation(.spring()) { offset = .zero }
                    paused = true
                    openInPreferredMusicApp(item.music)
                } else if abs(offset.height) > abs(offset.width) { withAnimation(.spring()) { offset = .zero } }
                // In Müzik listem: right removes, left sends the song to the back.
                else if offset.width > threshold { decide(item, list ? .remove : .save, fly: CGSize(width: threshold * 6, height: 0)) }
                else if offset.width < -threshold { decide(item, list ? .keep : .skip, fly: CGSize(width: -threshold * 6, height: 0)) }
                else { withAnimation(.spring()) { offset = .zero } }
            }
    }

    private func decide(_ item: MusicCard, _ action: MusicDiscoveryStore.Action, fly: CGSize) {
        guard !busy else { return }
        busy = true
        withAnimation(.easeIn(duration: 0.24)) { offset = fly }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            onDecision(item, action)
            var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { offset = .zero }
            paused = false
            busy = false
        }
    }

    private var bar: some View {
        Button { if let first = cards.first { onAdd(first.music) } } label: {
            PosterAddLabel(url: cards.first?.music.artworkUrl, fallback: musicTone, busy: busy)
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .padding(.horizontal, 8).padding(.vertical, 8)
        .background(Color.black.opacity(0.55), in: Capsule())
        .liquidGlass(Capsule(), role: .chrome)
    }
}
