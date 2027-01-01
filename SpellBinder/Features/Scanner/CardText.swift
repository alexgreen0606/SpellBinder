import Foundation

/// What can be read on a card that tells which printing it is.
///
/// Cards since 2015 have their set's code and number in the bottom left corner. The ones since 1998 have at least the
/// number, and most of them have the year.
nonisolated struct CardText: Hashable, Sendable {
    /// The lines at the top, of which one is usually the name.
    var nameLines: [String] = []
    /// Capitalized, like `DOM`.
    var setCode: String?
    /// Without leading zeros.
    var number: String?
    var year: String?
    /// Whether it says that it's a token. Those have a set of their own, with the same code printed on them.
    var isToken = false
    /// Whether the artist or the publisher is at the bottom, like on every card. Tells which way up it is.
    var hasCredits = false
    /// Whether they're at the top instead, because some text can be read upside down.
    var hasCreditsAtTop = false

    /// Whether it's enough to tell apart different printings of the same card.
    var identifiesPrinting: Bool {
        number != nil && (setCode != nil || year != nil)
    }

    /// Whether it has something that hardly anything but a card does. Other things with the same shape can have a title too.
    var hasCardDetails: Bool { identifiesPrinting || hasCredits }

    /// Adds what's missing from another look at the same card.
    func completed(with other: CardText) -> CardText {
        var text = self
        if text.nameLines.isEmpty {
            text.nameLines = other.nameLines
        }
        // Not one without the other, because either could have been misread.
        if !text.identifiesPrinting, other.identifiesPrinting {
            text.setCode = other.setCode
            text.number = other.number
            text.isToken = other.isToken
            text.year = other.year
        }
        text.setCode = text.setCode ?? other.setCode
        text.number = text.number ?? other.number
        text.year = text.year ?? other.year
        return text
    }

    /// How closely the name of a card matches one of the lines, from 0 to 1.
    func similarity(to names: [String]) -> Double {
        let names = names.flatMap { [$0] + $0.components(separatedBy: " // ") }.map(Self.letters)
        return nameLines.map(Self.letters).flatMap { line in
            names.map { name in Self.similarity(of: line, to: name) }
        }.max() ?? 0
    }

    private static func similarity(of line: [Character], to name: [Character]) -> Double {
        guard line.count > 2, name.count > 2 else { return line == name ? 1 : 0 }
        // The mana cost can end up in the same line.
        let start = line.prefix(name.count + 1)
        return [line, Array(start)].map { text in
            1 - Double(text.difference(from: name).count) / Double(text.count + name.count)
        }.max() ?? 0
    }

    private static func letters(of text: String) -> [Character] {
        Array(text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter(\.isLetter))
    }
}

nonisolated extension CardText {
    /// Finds the set, number, and year in the lines at the bottom of a card, from top to bottom.
    init(nameLines: [String], bottomLines: [String]) {
        self.nameLines = nameLines
        let lines = bottomLines.map { $0.uppercased() }

        // Like `DOM • EN`. The dot is a star on foils, and gets read as all kinds of things. There
        // has to be something, or it could be the end of the artist's name.
        let setPattern = #/(?:^|[^A-Z0-9])([A-Z0-9]{3,5})(?:\s?[^A-Z0-9\s]\s?|\s)(?:EN|SP|ES|FR|DE|IT|PT|JP|JA|KR|KO|RU|CS|CT|PH)(?:[^A-Z]|$)/#
        for line in lines {
            if let match = line.firstMatch(of: setPattern), match.1.contains(where: \.isLetter) {
                setCode = String(match.1)
                break
            }
        }

        // Like `123/269`, which can't be anything else.
        for line in lines {
            if let match = line.firstMatch(of: #/(?:^|[^0-9])([0-9OIL]{1,3}[A-Z]?)\s?\/\s?[0-9OIL]{2,3}(?:[^0-9]|$)/#) {
                number = Self.number(from: match.1)
                break
            }
        }
        // Like `R 0123` or `0123 R`.
        if number == nil {
            for line in lines {
                let match = line.firstMatch(of: #/^[^A-Z0-9]*([CURMTSLB])\s?([0-9OIL]{3,4}[A-Z]?)(?:[^0-9A-Z]|$)/#)
                if let match {
                    number = Self.number(from: match.2)
                    isToken = match.1 == "T"
                    break
                }
                if let match = line.firstMatch(of: #/^[^A-Z0-9]*([0-9]{3,4}[A-Z]?)(?:\s*([CURMTSLB]))?\s*$/#) {
                    number = Self.number(from: match.1)
                    isToken = match.2 == "T"
                    break
                }
            }
        }

        hasCredits = lines.contains(where: Self.isCredits)
        hasCreditsAtTop = nameLines.map { $0.uppercased() }.contains(where: Self.isCredits)
        // Like `© 1993-2009 Wizards of the Coast`. The last one is when the card came out.
        let copyrightLine = lines.first { $0.contains("WIZARDS") || $0.contains("COAST") || $0.contains("©") }
        year = copyrightLine?.matches(of: #/(?:19|20)[0-9]{2}/#).last.map { String($0.0) }
    }

    private static func isCredits(_ line: String) -> Bool {
        ["ILLUS", "©", "WIZARDS"].contains(where: line.contains)
    }

    private static func number(from text: Substring) -> String? {
        let suffix = text.last.map { $0.isLetter && !"OIL".contains($0) } == true ? String(text.suffix(1)).lowercased() : ""
        let digits = text.dropLast(suffix.count)
            .replacing("O", with: "0").replacing("I", with: "1").replacing("L", with: "1")
        return Int(digits).flatMap { $0 > 0 ? "\($0)\(suffix)" : nil }
    }
}
