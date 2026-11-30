import Foundation

struct CsvImportTable: Identifiable {
    let id = UUID()
    let rows: [[String]]
    var artistColumn: Int
    var titleColumn: Int
    var urlColumn: Int?
    var hasHeader: Bool

    init(text: String) {
        rows = Self.parse(text)
        let first = rows.first ?? []
        let normalized = first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        artistColumn = normalized.firstIndex(where: { ["artist", "artists", "artist name", "исполнитель", "артист"].contains($0) }) ?? 0
        titleColumn = normalized.firstIndex(where: { ["title", "track", "track name", "song", "название", "трек"].contains($0) }) ?? min(1, max(0, first.count - 1))
        urlColumn = normalized.firstIndex(where: { $0.contains("url") || $0.contains("link") || $0.contains("ссыл") })
        hasHeader = urlColumn != nil || normalized.contains(where: { ["artist", "artists", "artist name", "title", "track", "track name", "song", "исполнитель", "артист", "название", "трек"].contains($0) })
    }

    var importLines: [String] {
        rows.dropFirst(hasHeader ? 1 : 0).compactMap { row in
            guard row.indices.contains(titleColumn) else { return nil }
            if let urlColumn, row.indices.contains(urlColumn) {
                let url = row[urlColumn].trimmingCharacters(in: .whitespacesAndNewlines)
                if !url.isEmpty { return url }
            }
            let title = row[titleColumn].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let artist = row.indices.contains(artistColumn) ? row[artistColumn].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return artist.isEmpty ? title : "\(artist) - \(title)"
        }
    }

    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var index = text.startIndex
        func endField() { row.append(field); field = "" }
        func endRow() {
            endField()
            if row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { rows.append(row) }
            row = []
        }
        while index < text.endIndex {
            let char = text[index]
            if char == "\"" {
                let next = text.index(after: index)
                if quoted, next < text.endIndex, text[next] == "\"" {
                    field.append("\"")
                    index = text.index(after: next)
                    continue
                }
                quoted.toggle()
            } else if char == "," && !quoted {
                endField()
            } else if (char == "\n" || char == "\r" || char == "\r\n") && !quoted {
                endRow()
                if char == "\r" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\n" { index = next }
                }
            } else {
                field.append(char)
            }
            index = text.index(after: index)
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }
}
