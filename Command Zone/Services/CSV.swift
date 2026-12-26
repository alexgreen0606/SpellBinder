import Foundation

/// Reads files of comma-separated values.
nonisolated enum CSV {
    /// The fields of every row that isn't blank, including the header.
    static func rows(in data: Data) -> [[String]] {
        let quote = UInt8(ascii: "\"")
        let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
        // Goes by bytes, because Swift would treat the two that end a line on Windows as one character.
        var bytes = Array(data)[...]
        if bytes.starts(with: byteOrderMark) {
            bytes = bytes.dropFirst(byteOrderMark.count)
        }

        var rows: [[String]] = []
        var row: [String] = []
        var field: [UInt8] = []
        var isQuoted = false

        func endField() {
            row.append(String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)
        }
        func endRow() {
            endField()
            if row.contains(where: { !$0.isEmpty }) {
                rows.append(row)
            }
            row = []
        }

        while let byte = bytes.popFirst() {
            if isQuoted {
                if byte != quote {
                    field.append(byte)
                } else if bytes.first == quote {
                    // Two quotes in a row stand for one that's part of the text.
                    field.append(quote)
                    bytes = bytes.dropFirst()
                } else {
                    isQuoted = false
                }
                continue
            }
            switch byte {
            case quote where field.isEmpty: isQuoted = true
            case UInt8(ascii: ","): endField()
            case UInt8(ascii: "\n"): endRow()
            case UInt8(ascii: "\r"): break
            default: field.append(byte)
            }
        }
        // The last row might not end with a line break.
        endRow()
        return rows
    }
}
