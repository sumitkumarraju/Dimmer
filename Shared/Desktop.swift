import Foundation

struct DesktopAction: Codable {
    enum Kind: String, Codable {
        case click, twice, right, move, down, drag, up, scroll, text, key
    }
    var kind: Kind
    var x: Double = 0
    var y: Double = 0
    var dy: Int = 0
    var value: String = ""
    var valid: Bool {
        guard (0...1).contains(x), (0...1).contains(y), (-1200...1200).contains(dy) else { return false }
        switch kind {
        case .text: return !value.isEmpty && value.utf16.count <= 256 && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        case .key: return Self.keys[value] != nil
        default: return value.isEmpty
        }
    }
    static let keys: [String:UInt16] = ["Return":36, "Tab":48, "Delete":51, "Esc":53, "←":123, "→":124, "↓":125, "↑":126]
}

struct DesktopPacket: Codable {
    var message: String?
    var image: Data?
    var control = false
    var sequence: UInt64 = 0
    var sets:[Data]?
    var display:UInt32?
}
