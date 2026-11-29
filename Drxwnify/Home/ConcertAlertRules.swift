import Foundation

/// Концерт в «Афише» (`concerts/Concerts.kt`): Петербург и Ленобласть.
struct Concert: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    /// Начало, мс с 1970.
    var start: Int64
    var venue: String
    var locality: String
    /// Самый дешёвый билет, ₽; 0 — бесплатно, nil — не указано.
    var price: Int?
    var genres: [String]
    var imageUrl: String?
    var url: String
    var sources: [String]
    var altUrl: String?
    var timeKnown: Bool

    var date: Date { Date(timeIntervalSince1970: Double(start) / 1000) }
    var isFree: Bool { price == 0 }
    var families: Set<String> { ConcertGenres.families(genres) }
}

struct ConcertTaste: Hashable {
    var genres: Set<String>
    var maxPrice: Int
}

enum ConcertGenres {
    static let defaultTaste: Set<String> = ["Метал", "Рок", "Панк", "Хардкор", "Альтернатива", "Экспериментальная", "Готика", "Джаз/блюз"]

    static let order = [
        "Метал", "Рок", "Панк", "Хардкор", "Альтернатива", "Экспериментальная", "Готика", "Электроника",
        "Джаз/блюз", "Фолк", "Акустика", "Ска/регги", "Симфоническая", "Кавер", "Поп", "Рэп", "Шансон", "Мюзикл",
    ]

    private static let rules: [(String, [String])] = [
        ("Метал", ["metal", "метал", "grind", "doom", "sludge", "deathcore", "metalcore", "грайнд", "дум"]),
        ("Хардкор", ["hardcore", "хардкор", "emocore", "эмокор", "metalcore", "deathcore", "core"]),
        ("Панк", ["punk", "панк", "ска-панк"]),
        ("Рок", ["rock", "рок", "grunge", "гранж", "stoner", "стоунер", "glam", "rockabilly", "surf", "garage"]),
        ("Альтернатива", ["alternative", "альтернатив", "indie", "инди", "shoegaze", "шугейз"]),
        ("Экспериментальная", ["post", "пост", "noise", "нойз", "experimental", "эксперимент", "avant", "авангард", "ambient", "эмбиент", "progressive", "прогрес", "math", "мат-рок", "instrumental", "инструментал"]),
        ("Готика", ["gothic", "готик", "industrial", "индастриал", "ebm", "darkwave", "дарквейв", "neue deutsche", "ndh", "dark metal"]),
        ("Электроника", ["electronic", "электрон", "techno", "техно", "house", "хаус", "trip-hop", "синтивейв", "synth"]),
        ("Джаз/блюз", ["jazz", "джаз", "blues", "блюз", "soul", "соул", "funk", "фанк"]),
        ("Фолк", ["folk", "фолк", "бард", "country", "кантри", "ethno", "этно", "neofolk"]),
        ("Акустика", ["acoustic", "акустик"]),
        ("Ска/регги", ["reggae", "регги", "ska", "ска"]),
        ("Симфоническая", ["symphonic", "симфон", "classical", "классик"]),
        ("Кавер", ["cover", "кавер", "tribute", "трибьют"]),
        ("Поп", ["pop", "поп", "эстрад"]),
        ("Рэп", ["rap", "реп", "рэп", "hip-hop", "хип-хоп"]),
        ("Шансон", ["шансон", "chanson"]),
        ("Мюзикл", ["мюзикл", "musical"]),
    ]

    static func families(_ genres: [String]) -> Set<String> {
        var out = Set<String>()
        for genre in genres {
            let lower = genre.lowercased()
            let words = lower.components(separatedBy: CharacterSet(charactersIn: " /-,"))
            for (family, keys) in rules where keys.contains(where: { key in
                key.count <= 3 ? words.contains(key) : lower.contains(key)
            }) {
                out.insert(family)
            }
        }
        return out
    }

    static func fits(_ concert: Concert, taste: Set<String>) -> Bool {
        !concert.families.isEmpty && !concert.families.isDisjoint(with: taste)
    }

    static func recommend(_ all: [Concert], taste: Set<String>, maxPrice: Int, days: Int = 7, limit: Int = 12,
                          now: Date = Date()) -> [Concert] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        let today = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: days, to: today) else { return [] }
        let window = all.filter {
            let day = calendar.startOfDay(for: $0.date)
            return day >= today && day < end && fits($0, taste: taste)
        }
        let cheap = window.filter { concert in concert.price.map { price in price <= maxPrice } ?? false }.sorted { $0.start < $1.start }
        let unknown = window.filter { $0.price == nil }.sorted { $0.start < $1.start }
        return Array((cheap + unknown).prefix(limit))
    }
}

/// Формат `concerts/rules` Android: все заданные условия обязательны, значения внутри списка — любые.
struct ConcertRule: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var maxPrice: Int?
    var freeOnly = false
    var genres: Set<String> = []
    var venues: Set<String> = []
    var enabled = true

    var hasCriteria: Bool { freeOnly || maxPrice != nil || !genres.isEmpty || !venues.isEmpty }
    var copyWithoutIdentity: ConcertRule {
        var copy = self
        copy.id = ""
        copy.enabled = true
        return copy
    }

    func matches(_ concert: Concert) -> Bool {
        guard hasCriteria else { return false }
        if freeOnly && !concert.isFree { return false }
        if let maxPrice = maxPrice, (concert.price ?? Int.max) > maxPrice { return false }
        if !genres.isEmpty && concert.families.isDisjoint(with: genres) { return false }
        if !venues.isEmpty && !venues.contains(where: { $0.caseInsensitiveCompare(concert.venue) == .orderedSame }) { return false }
        return true
    }

    private enum CodingKeys: String, CodingKey { case id, maxPrice = "p", freeOnly = "f", genres = "g", venues = "v", enabled = "e" }

    init(id: String = UUID().uuidString, maxPrice: Int? = nil, freeOnly: Bool = false, genres: Set<String> = [], venues: Set<String> = [], enabled: Bool = true) {
        self.id = id
        self.maxPrice = maxPrice
        self.freeOnly = freeOnly
        self.genres = genres
        self.venues = venues
        self.enabled = enabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        maxPrice = try c.decodeIfPresent(Int.self, forKey: .maxPrice)
        freeOnly = try c.decodeIfPresent(Bool.self, forKey: .freeOnly) ?? false
        genres = Set(try c.decodeIfPresent([String].self, forKey: .genres) ?? [])
        venues = Set(try c.decodeIfPresent([String].self, forKey: .venues) ?? [])
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(maxPrice, forKey: .maxPrice)
        try c.encode(freeOnly, forKey: .freeOnly)
        try c.encode(genres.sorted(), forKey: .genres)
        try c.encode(venues.sorted(), forKey: .venues)
        try c.encode(enabled, forKey: .enabled)
    }
}

enum ConcertAlertKind: String {
    case week = "w"
    case day = "d"
}

struct ConcertAlert: Hashable {
    var concert: Concert
    var kind: ConcertAlertKind
    var fireDate: Date
}

enum ConcertAlertRules {
    static func load(from defaults: UserDefaults) -> [ConcertRule] {
        guard let text = defaults.string(forKey: "rules"), let data = text.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([ConcertRule].self, from: data)) ?? []
    }

    static func save(_ rules: [ConcertRule], to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(rules), let text = String(data: data, encoding: .utf8) else { return }
        defaults.set(text, forKey: "rules")
    }

    static func due(concerts: [Concert], rules: [ConcertRule], now: Date = Date()) -> [ConcertAlert] {
        let active = rules.filter { $0.enabled && $0.hasCriteria }
        guard !active.isEmpty else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        var out: [ConcertAlert] = []
        for concert in concerts.sorted(by: { $0.start < $1.start }) where active.contains(where: { $0.matches(concert) }) {
            let day = calendar.startOfDay(for: concert.date)
            let dates: [(ConcertAlertKind, Date?)] = [
                (.week, calendar.date(byAdding: .day, value: -7, to: day)),
                (.day, day),
            ]
            for (kind, morning) in dates {
                guard let morning = morning else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: morning)
                components.hour = 10
                components.minute = 0
                components.second = 0
                components.timeZone = calendar.timeZone
                guard let fireDate = calendar.date(from: components), fireDate > now else { continue }
                out.append(ConcertAlert(concert: concert, kind: kind, fireDate: fireDate))
            }
        }
        return out.sorted {
            if $0.fireDate != $1.fireDate { return $0.fireDate < $1.fireDate }
            return $0.concert.start < $1.concert.start
        }
    }
}
