public struct LiveTranscript: Equatable, Sendable {
  public static let maximumAlignmentOffset = 12

  public private(set) var stable: [String] = []
  public private(set) var tentative: [String] = []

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
    let previous = words
    if cropped {
      let alignment = Self.croppedAlignment(previous: previous, current: current)
      stable = Array(previous[..<alignment.offset]) + Array(current[..<alignment.run])
      tentative = Array(current[alignment.run...])
    } else {
      let settled = Self.settledCount(previous: previous, current: current)
      stable = Array(current[..<settled])
      tentative = Array(current[settled...])
    }
  }

  static func settledCount(previous: [String], current: [String]) -> Int {
    guard !previous.isEmpty, !current.isEmpty else { return 0 }
    let previousKeys = previous.map(key)
    let currentKeys = current.map(key)
    var best = 0
    for offset in 0...min(maximumAlignmentOffset, previousKeys.count - 1) {
      best = max(best, matchingRun(previousKeys, from: offset, currentKeys))
    }
    return best
  }

  static func croppedAlignment(previous: [String], current: [String]) -> (offset: Int, run: Int) {
    let fallback = max(previous.count - current.count, 0)
    guard !previous.isEmpty, !current.isEmpty else { return (current.isEmpty ? previous.count : fallback, 0) }
    let previousKeys = previous.map(key)
    let currentKeys = current.map(key)
    let minimumRun = min(2, currentKeys.count)
    var best = (offset: fallback, run: 0)
    for offset in max(fallback - maximumAlignmentOffset, 0)..<previousKeys.count {
      let run = matchingRun(previousKeys, from: offset, currentKeys)
      if run >= minimumRun, run > best.run {
        best = (offset, run)
      }
    }
    return best
  }

  static func matchingRun(_ previous: [String], from offset: Int, _ current: [String]) -> Int {
    var run = 0
    while offset + run < previous.count, run < current.count, previous[offset + run] == current[run] {
      run += 1
    }
    return run
  }

  static func key(_ word: String) -> String {
    String(word.lowercased().filter { $0.isLetter || $0.isNumber })
  }
}
