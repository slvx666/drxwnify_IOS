import Foundation

func testCsvImport() {
    section("CSV import")
    let table = CsvImportTable(text: "Artist,Track Name,YouTube URL\n\"AC, DC\",\"Back \"\"in\"\" Black\",https://youtu.be/abc\nDaft Punk,Get Lucky,\n")
    expect(table.rows.count == 3, "quoted comma and CRLF rows")
    expect(table.rows[1][0] == "AC, DC", "quoted comma")
    expect(table.rows[1][1] == "Back \"in\" Black", "escaped quote")
    expect(table.artistColumn == 0 && table.titleColumn == 1 && table.urlColumn == 2, "header mapping")
    expect(table.hasHeader, "header detected")
    expect(table.importLines == ["https://youtu.be/abc", "Daft Punk - Get Lucky"], "URL and artist-title lines")

    var noHeader = CsvImportTable(text: "Artist;Title\r\nA,B\r\n")
    expect(noHeader.rows.count == 2, "CRLF parsed")
    noHeader = CsvImportTable(text: "A,B\nC,D\n")
    noHeader.hasHeader = false
    expect(noHeader.importLines == ["A - B", "C - D"], "headerless CSV")
}
