public enum TranscriptText {
    static let numberWords: Set<String> = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
        "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
        "hundred", "thousand", "million", "billion",
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth",
    ]

    static let contractionSuffixes: [(suffix: String, word: String)] = [
        ("'m", "am"), ("'re", "are"), ("'ve", "have"), ("'ll", "will"), ("'d", "would"), ("'s", "is"),
    ]

    public static func tokens(_ text: String) -> [String] {
        text.lowercased()
            .replacing("\u{2019}", with: "'")
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }
            .map(String.init)
    }

    public static func contentWords(_ text: String) -> [String] {
        tokens(text)
            .flatMap(expand)
            .filter { !$0.isEmpty && !isNumber($0) }
    }

    static func expand(_ token: String) -> [String] {
        if token == "can't" { return ["can", "not"] }
        if token == "won't" { return ["will", "not"] }
        if token.hasSuffix("n't") { return [String(token.dropLast(3)), "not"] }
        for (suffix, word) in contractionSuffixes where token.hasSuffix(suffix) {
            return [String(token.dropLast(suffix.count)), word]
        }
        return [token]
    }

    static func isNumber(_ token: String) -> Bool {
        numberWords.contains(token) || token.first?.isNumber == true
    }
}
