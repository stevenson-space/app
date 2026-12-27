import Testing
@testable import ScheduleKit

@Suite("Course suggestions")
struct CourseCatalogTests {
    @Test("Finds a course by what students call it", arguments: [
        ("apush", "AP US History"), ("ap ush", "AP US History"), ("AP U.S. History", "AP US History"),
        ("calc bc", "AP Calculus BC"), ("ap lang", "AP English Language and Composition"),
        ("ap lit", "AP English Literature and Composition"), ("apes", "AP Environmental Science"),
        ("apcsa", "AP Computer Science A"), ("csp", "AP Computer Science Principles"),
        ("ap gov", "AP US Government"), ("precalc", "Precalculus"), ("gym", "PE"), ("P.E.", "PE"),
        ("us history", "US History"), ("english 9", "English 9"), ("chem", "Chemistry"),
    ])
    func nicknames(typed: String, expected: String) {
        #expect(CourseCatalog.suggestions(for: typed).first == expected)
    }

    @Test("Offers every version of a course that fits")
    func severalMatches() {
        #expect(CourseCatalog.suggestions(for: "ap calc") == ["AP Calculus AB", "AP Calculus BC"])
        #expect(CourseCatalog.suggestions(for: "ap cs") == ["AP Computer Science A", "AP Computer Science Principles"])
        #expect(CourseCatalog.suggestions(for: "bio") == ["Biology", "AP Biology"])
    }

    @Test("Keeps to the limit, and says nothing until something is typed")
    func limits() {
        #expect(CourseCatalog.suggestions(for: "a").count == 4)
        #expect(CourseCatalog.suggestions(for: "a", limit: 2).count == 2)
        #expect(CourseCatalog.suggestions(for: "").isEmpty)
        #expect(CourseCatalog.suggestions(for: "  ").isEmpty)
        #expect(CourseCatalog.suggestions(for: "underwater basket weaving").isEmpty)
    }

    @Test("Spells a course as the school does, and leaves other names alone")
    func spelling() {
        #expect(CourseCatalog.course(named: "ap biology ") == "AP Biology")
        #expect(CourseCatalog.course(named: "Ap U.S. History") == "AP US History")
        #expect(CourseCatalog.course(named: "p.e.") == "PE")
        #expect(CourseCatalog.course(named: "ap calc") == nil)
        #expect(CourseCatalog.course(named: "") == nil)
    }
}
