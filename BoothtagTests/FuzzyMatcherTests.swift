import Testing
@testable import Boothtag

struct FuzzyMatcherTests {
    @Test func emptyQueryMatchesEverything() {
        #expect(FuzzyMatcher.rank("", ["A", "B"]) == [0, 1])
    }

    @Test func prefixBeatsSubstringBeatsSubsequence() {
        let names = ["Client Work", "Work", "Homework", "Wxoxrxk"]
        #expect(FuzzyMatcher.rank("work", names) == [1, 0, 2, 3])
    }

    @Test func caseAndWidthInsensitive() {
        #expect(FuzzyMatcher.score("CODE", in: "code") != nil)
        #expect(FuzzyMatcher.score("ｃｏｄｅ", in: "Code") != nil)
    }

    @Test func chineseNames() {
        #expect(FuzzyMatcher.rank("工作", ["私人", "工作室", "客戶工作"]) == [1, 2])
    }

    @Test func noMatch() {
        #expect(FuzzyMatcher.score("xyz", in: "Desktop 1") == nil)
    }
}
