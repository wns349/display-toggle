// Unit tests for the pure parts of the app. Run with scripts/test.sh.
import Foundation

displayKeysTests()
nicknameTests()
lastDisplayGuardTests()
sleepRestoreTests()
displayTests()
shortcutTests()
shortcutRulesTests()
shortcutProblemTests()
recorderKeyTests()
hotKeyActionTests()

print("\n\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
