// A tiny test harness: Command Line Tools have no XCTest, so the tests are a plain executable.
import Foundation

var failures = 0
var passes = 0

func suite(_ name: String, _ body: () -> Void) {
    print("\n\(name)")
    body()
}

func check(_ ok: Bool, _ what: String, file: String = #fileID, line: Int = #line) {
    if ok { passes += 1; print("  ok   \(what)") }
    else { failures += 1; print("  FAIL \(what) (\(file):\(line))") }
}

func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ what: String, file: String = #fileID, line: Int = #line) {
    check(actual == expected, actual == expected ? what : "\(what): got \(actual), expected \(expected)", file: file, line: line)
}
