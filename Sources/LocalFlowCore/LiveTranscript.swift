public struct LiveTranscript: Equatable, Sendable {
    public static let maximumAlignmentOffset = 12

    public private(set) var stable: [String] = []
    public private(set) var tentative: [String] = []
    public private(set) var isCropped = false

    public init() {}

    public var words: [String] { stable + tentative }
    public var isEmpty: Bool { stable.isEmpty && tentative.isEmpty }

    public mutating func update(_ text: String, isCropped cropped: Bool) {
        var current = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if cropped, current.count > 1 {
            current.removeFirst()
        }
        if let last = current.last, last.hasSuffix("."), !last.hasSuffix("..") {
            current[current.count - 1] = String(last.dropLast())
        }
        let settled = Self.settledCount(previous: words, current: current)
        stable = Array(current[..<settled])
        tentative = Array(current[settled...])
        isCropped = cropped
    }

    public func tail(maximumWords: Int) -> (isTruncated: Bool, stable: [String], tentative: [String]) {
        let all = words
        guard all.count > maximumWords else { return (isCropped, stable, tentative) }
        let dropCount = all.count - maximumWords
        if dropCount >= stable.count {
            return (true, [], Array(tentative.dropFirst(dropCount - stable.count)))
        }
        return (true, Array(stable.dropFirst(dropCount)), tentative)
    }

    static func settledCount(previous: [String], current: [String]) -> Int {
        guard !previous.isEmpty, !current.isEmpty else { return 0 }
        let previousKeys = previous.map(key)
        let currentKeys = current.map(key)
        var best = 0
        for offset in 0...min(maximumAlignmentOffset, previousKeys.count - 1) {
            var run = 0
            while offset + run < previousKeys.count, run < currentKeys.count, previousKeys[offset + run] == currentKeys[run] {
                run += 1
            }
            best = max(best, run)
        }
        return best
    }

    static func key(_ word: String) -> String {
        String(word.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}
