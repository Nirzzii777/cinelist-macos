import Foundation
import Testing

func expectTrue(_ value: @autoclosure () -> Bool, _ message: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
    if message.isEmpty { #expect(value(), sourceLocation: sourceLocation) } else { #expect(value(), Comment(rawValue: message), sourceLocation: sourceLocation) }
}
func expectFalse(_ value: @autoclosure () -> Bool, _ message: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
    if message.isEmpty { #expect(!value(), sourceLocation: sourceLocation) } else { #expect(!value(), Comment(rawValue: message), sourceLocation: sourceLocation) }
}
func expectEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
    if message.isEmpty { #expect(a == b, sourceLocation: sourceLocation) } else { #expect(a == b, Comment(rawValue: message), sourceLocation: sourceLocation) }
}
func expectEqual(_ a: Double, _ b: Double, accuracy: Double, sourceLocation: SourceLocation = #_sourceLocation) { #expect(abs(a - b) <= accuracy, sourceLocation: sourceLocation) }
func expectNil<T>(_ value: T?, sourceLocation: SourceLocation = #_sourceLocation) { #expect(value == nil, sourceLocation: sourceLocation) }
func expectThrows<T>(_ expression: @autoclosure () throws -> T, _ message: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
    var threw = false
    do { _ = try expression() } catch { threw = true }
    if message.isEmpty { #expect(threw, sourceLocation: sourceLocation) } else { #expect(threw, Comment(rawValue: message), sourceLocation: sourceLocation) }
}
func fail(_ message: String = "Unexpected success", sourceLocation: SourceLocation = #_sourceLocation) { Issue.record(Comment(rawValue: message), sourceLocation: sourceLocation) }
