import Foundation

// Typos in the address field: a word with a letter wrong, missing or
// swapped still finds what it meant (#762). Only a fallback, ranked below
// exact matches.
//
// Exact matches and ASCII queries stay on bytes. A typo in any other
// word costs one edit per letter, however many bytes spell it.

public enum Fuzzy {
    /// A page changes far less often than it is searched. Remember which
    /// letters can start a match, including a first-pair swap.
    /// Three bits per letter keep unrelated words from passing too often.
    /// Collisions only cost an extra check. Character hashes agree for
    /// composed and decomposed spellings.
    struct Initials: Sendable {
        fileprivate let isASCII: Bool
        private var bits: UInt64 = 0

        init(_ text: String) {
            isASCII = !text.utf8.contains(where: { $0 >= 0x80 })
            guard !isASCII else { return }
            var position = 0
            for letter in text {
                guard letter.isLetter || letter.isNumber else { position = 0; continue }
                if position < 2 { bits |= Self.mask(letter) }
                position += 1
            }
        }

        fileprivate static func mask(_ letter: Character) -> UInt64 {
            let hash = letter.hashValue
            return (1 &<< hash) | (1 &<< (hash >> 6)) | (1 &<< (hash >> 12))
        }

        fileprivate func admits(_ word: Word) -> Bool {
            if isASCII { return word.letters?.first?.isASCII ?? true }
            return bits & word.initial == word.initial
        }
    }

    /// Prepared once per query. One letter can span several UTF-8 bytes,
    /// and swapping two such letters still costs just one edit.
    public struct Word {
        fileprivate let bytes: [UInt8]
        fileprivate let letters: [Character]?
        fileprivate let ascii: [UInt8]
        fileprivate let initial: UInt64

        var allowsTypo: Bool { (letters?.count ?? bytes.count) >= 4 }

        public init(_ bytes: [UInt8]) {
            self.bytes = bytes
            letters = bytes.contains { $0 >= 0x80 } ? Array(String(decoding: bytes, as: UTF8.self)) : nil
            initial = letters?.first.map(Initials.mask) ?? 0
            // Against an ASCII page, each other letter is a single
            // mismatch. No byte there can equal this placeholder.
            ascii = letters?.map { $0.asciiValue ?? 0xff } ?? bytes
        }

        public func nearly(in text: String) -> Bool {
            var text = text
            return text.withUTF8 { Fuzzy.nearly(self, in: $0) }
        }
    }

    /// 1 if every word is in `text` as typed, 0 if one needed a typo
    /// forgiven, nil if one isn't there. Both are lowercased.
    public static func match(_ typed: [[UInt8]], in text: String) -> Int? {
        match(typed.map(Word.init), in: text)
    }

    /// History has already offered exact matches. Only one word needs
    /// a plausible start here. The others may match inside a word.
    static func hasTypo(_ typed: [Word], in text: String, initials: Initials) -> Bool {
        guard typed.contains(where: { $0.allowsTypo && initials.admits($0) }) else { return false }
        return match(typed, in: text, initials: initials) == 0
    }

    static func match(_ typed: [Word], in text: String, initials: Initials? = nil) -> Int? {
        var text = text
        return text.withUTF8 { text in
            var slipped = false
            for word in typed where !contains(text, word.bytes) {
                guard nearly(word, in: text, initials: initials) else { return nil }
                slipped = true
            }
            return slipped ? 0 : 1
        }
    }

    /// Whether a word in `text` starts with `typed`, allowing one typo, or
    /// two in long words. None under four letters, where a guess is noise.
    public static func nearly(_ typed: [UInt8], in text: String) -> Bool {
        Word(typed).nearly(in: text)
    }

    /// "dwn" for downloads: the letters in order, starting with the first.
    public static func abbreviates(_ typed: some StringProtocol, _ word: some StringProtocol) -> Bool {
        guard let first = typed.first, word.first == first else { return false }
        var rest = typed.dropFirst()[...]
        for letter in word.dropFirst() where letter == rest.first { rest = rest.dropFirst() }
        return rest.isEmpty
    }

    public static func contains(_ text: UnsafeBufferPointer<UInt8>, _ word: [UInt8]) -> Bool {
        word.withUnsafeBytes { memmem(text.baseAddress, text.count, $0.baseAddress, $0.count) != nil }
    }

    /// Whether `word` starts a word of `text`: "api" in "team/api", not "rapid".
    public static func startsWord(_ word: [UInt8], in text: UnsafeBufferPointer<UInt8>) -> Bool {
        guard let base = text.baseAddress, !word.isEmpty, text.count >= word.count else { return false }
        let anywhere = !inWord(word[0])
        return word.withUnsafeBytes { word in
            var from = 0
            while from < text.count, let hit = memmem(base + from, text.count - from, word.baseAddress, word.count) {
                let at = UnsafeRawPointer(base).distance(to: hit)
                if anywhere || at == 0 || !inWord(text[at - 1]) { return true }
                from = at + 1
            }
            return false
        }
    }

    /// Letters and digits, and anything outside ASCII.
    private static func inWord(_ byte: UInt8) -> Bool {
        byte >= 0x80 || (byte >= 0x30 && byte <= 0x39) || (byte >= 0x61 && byte <= 0x7A)
    }

    private static func nearly(_ word: Word, in text: UnsafeBufferPointer<UInt8>, initials: Initials? = nil) -> Bool {
        guard word.allowsTypo else { return false }
        guard let letters = word.letters else {
            return nearly(word.bytes, in: text, inWord: inWord)
        }
        if initials?.isASCII ?? !text.contains(where: { $0 >= 0x80 }) {
            return letters[0].isASCII && nearly(word.ascii, in: text, inWord: inWord)
        }
        if let initials, !initials.admits(word) { return false }
        // Either of the first two letters can start the word. If both
        // need non-ASCII text, skip whole ASCII fields (usually the URL).
        // Keep the bordering spaces so combining marks stay attached.
        var range = text.indices
        if !letters[0].isASCII, !letters[1].isASCII {
            guard let first = text.firstIndex(where: { $0 >= 0x80 }),
                  let last = text.lastIndex(where: { $0 >= 0x80 }) else { return false }
            let start = text[..<first].lastIndex(of: 0x20) ?? 0
            let end = text[last...].firstIndex(of: 0x20).map { $0 + 1 } ?? text.count
            range = start..<end
        }
        let source = String(decoding: text[range], as: UTF8.self)
        // Even a swap needs the first letter. Compare Characters here:
        // the same letter can have different UTF-8 spellings.
        guard source.contains(letters[0]) else { return false }
        return Array(source).withUnsafeBufferPointer { buffer in
            nearly(letters, in: buffer) { $0.isLetter || $0.isNumber }
        }
    }

    private static func nearly<Letter: Equatable>(_ typed: [Letter], in text: UnsafeBufferPointer<Letter>,
                                                  inWord: (Letter) -> Bool) -> Bool {
        let allowed = typed.count < 8 ? 1 : 2
        // Edit distance to the start of each word, where swapping two
        // letters counts as one. Rows are reused across words.
        let width = typed.count + allowed + 1
        // Made at the first word worth measuring: most texts have none, and
        // this runs for every page in the history on every key.
        var before: [Int] = []
        var above: [Int] = []
        var row: [Int] = []
        var start = 0
        while start < text.count {
            guard inWord(text[start]) else { start += 1; continue }
            var end = start
            while end < text.count, inWord(text[end]) { end += 1 }
            defer { start = end }
            let word = UnsafeBufferPointer(rebasing: text[start..<end])
            // People rarely get the first letter wrong, so require it (or a
            // swap with the second). This skips most words cheaply.
            guard word.count >= 2, word.count >= typed.count - allowed,
                  word[0] == typed[0] || (word[0] == typed[1] && word[1] == typed[0])
            else { continue }
            if row.isEmpty {
                before = [Int](repeating: 0, count: width)
                above = before
                row = before
            }
            let columns = min(word.count, width - 1)
            for j in 0...columns { above[j] = j }
            var far = false
            for i in 1...typed.count {
                row[0] = i
                var least = i
                // A length difference alone costs that many edits. Only
                // visit the band that can still match. Fence off both
                // edges since the reused rows can hold an earlier word.
                let low = max(1, i - allowed), high = min(columns, i + allowed)
                if low > 1 { row[low - 1] = allowed + 1 }
                if high < columns { row[high + 1] = allowed + 1 }
                for j in low...high {
                    var best = min(above[j] + 1, row[j - 1] + 1, above[j - 1] + (typed[i - 1] == word[j - 1] ? 0 : 1))
                    if i > 1, j > 1, typed[i - 1] == word[j - 2], typed[i - 2] == word[j - 1] {
                        best = min(best, before[j - 2] + 1)
                    }
                    row[j] = best
                    least = min(least, best)
                }
                // Already too many typos.
                if least > allowed { far = true; break }
                (before, above, row) = (above, row, before)
            }
            if !far, above[(typed.count - allowed)...columns].contains(where: { $0 <= allowed }) { return true }
        }
        return false
    }
}
