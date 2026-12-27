import Foundation

/// Stevenson's courses, for suggesting a class name as a student types it.
///
/// From the 2027–28 coursebook (d125.org/academics/course-selection) and the AP
/// list (d125.org/academics/advanced-placement). Online, blended and Lake County
/// Tech Campus versions are left out, and titles nobody says in full are
/// shortened: "English 9", not "English 9: Threads of Loyalty". Any other name
/// can still be typed, so a course missing here costs a suggestion, no more.
public enum CourseCatalog {
    /// The courses that match what has been typed so far, best first.
    public static func suggestions(for typed: String, limit: Int = 4) -> [String] {
        let words = words(in: typed)
        guard !words.isEmpty else { return [] }
        return courses
            .compactMap { course in course.rank(for: words).map { (rank: $0, name: course.name) } }
            // Sorting keeps no order between equals, so the list's own breaks the tie.
            .enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
            .prefix(limit)
            .map(\.element.name)
    }

    /// The course with exactly this name, however it was capitalized or
    /// punctuated, spelled as the school does.
    public static func course(named typed: String) -> String? {
        let words = words(in: typed)
        return courses.first { $0.words == words }?.name
    }

    /// "U.S." and "P.E." are single words, and case and accents don't matter.
    /// The plus stays, since Academic Literacy 2+ isn't Academic Literacy 2.
    fileprivate static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .filter { $0 != "." && $0 != "'" && $0 != "’" }
            .split { !$0.isLetter && !$0.isNumber && $0 != "+" }
            .map(String.init)
    }

    fileprivate struct Course {
        let name: String
        let words: [String]
        /// What students call it, a phrase each: "ap lang", "apush".
        let nicknames: [[String]]

        init(_ name: String, _ nicknames: String...) {
            self.name = name
            words = CourseCatalog.words(in: name)
            self.nicknames = nicknames.map(CourseCatalog.words)
        }

        /// How well the course fits, 0 the best, or nil when it doesn't.
        func rank(for typed: [String]) -> Int? {
            let joined = typed.joined()
            let phrases = [words] + nicknames
            // Run together, so "ap us", "apus" and "APUSH" all find APUSH.
            if phrases.contains(where: { $0.joined() == joined }) { return 0 }
            if phrases.contains(where: { $0.joined().hasPrefix(joined) }) { return 1 }
            // Every word typed starts one of the course's, in any order.
            let all = Set(phrases.joined())
            guard typed.allSatisfy({ word in all.contains { $0.hasPrefix(word) } }) else { return nil }
            return typed.allSatisfy { word in words.contains { $0.hasPrefix(word) } } ? 2 : 3
        }
    }

    /// Between courses that fit equally well, the earlier is offered first, so
    /// each subject runs from its most common course down.
    private static let courses: [Course] = [
        // Communication Arts
        Course("English 9", "freshman english"),
        Course("Sophomore English", "english 10"),
        Course("Junior English", "english 11"),
        Course("AP English Language and Composition", "ap lang", "ap language", "ap english lang"),
        Course("AP English Literature and Composition", "ap lit", "ap literature", "ap english lit"),
        Course("American Studies", "am studies", "amstud"),
        Course("World Literature", "world lit", "senior english", "english 12"),
        Course("Creative Writing"),
        Course("Creative Writing Seminar"),
        Course("Public Speaking", "speech"),
        Course("Writing for College"),
        Course("Mythology and Folklore", "myth"),
        Course("Film Genres", "topics in composition"),
        Course("Media Analysis", "topics in composition"),
        Course("Journalistic Writing", "journalism"),
        Course("Advanced Journalistic Writing", "advanced journalism"),
        Course("Broadcast Journalism"),
        Course("Publication Design and Production", "yearbook"),
        Course("Academic Literacy 1"),
        Course("Academic Literacy 2"),
        Course("Academic Literacy 2+"),
        Course("ELD 1", "english language development"),
        Course("ELD 2", "english language development"),
        Course("ELD 3 Language", "english language development"),
        Course("ELD 3 Literature", "english language development"),
        Course("ELD 4", "english language development"),
        Course("Current Events"),

        // Mathematics
        Course("Algebra 1", "alg 1", "math"),
        Course("Geometry", "geo", "math"),
        Course("Algebra 2", "alg 2", "math"),
        Course("Precalculus", "precalc", "math"),
        Course("Geometry AB/BC", "geo ab", "math"),
        Course("Algebra 2 AB/BC", "alg 2 ab", "math"),
        Course("AP Precalculus AB", "ap precalc ab"),
        Course("AP Precalculus BC", "ap precalc bc"),
        Course("AP Calculus AB", "ap calc ab", "calc ab"),
        Course("AP Calculus BC", "ap calc bc", "calc bc"),
        Course("AP Statistics", "ap stats"),
        Course("Data Science"),
        Course("Mathematical Modeling", "math modeling"),
        Course("Advanced Mathematical Decision Making", "amdm"),
        Course("College Multivariable Calculus", "multi", "multivar", "calc 3"),
        Course("College Linear Algebra", "lin alg"),
        Course("Mentor Math"),

        // Science
        Course("Biology"),
        Course("Chemistry"),
        Course("Physics"),
        Course("Earth Science"),
        Course("Human Anatomy and Physiology", "anatomy"),
        Course("Horticulture"),
        Course("Science Research"),
        Course("AP Biology"),
        Course("AP Chemistry"),
        Course("AP Physics 1"),
        Course("AP Physics 2"),
        Course("AP Physics C", "ap physics mechanics", "ap physics e and m"),
        Course("AP Environmental Science", "apes", "ap enviro"),

        // Social Studies
        Course("World History and Geography", "whg"),
        Course("US History", "ush", "united states history"),
        Course("Government", "civics"),
        Course("Economics"),
        Course("Psychology"),
        Course("Sociology"),
        Course("World Religions"),
        Course("Constitutional Law", "con law"),
        Course("Law in American Society"),
        Course("Global Relations"),
        Course("Philosophy and Political Theory"),
        Course("Political Thought and Its Literature"),
        Course("AP US History", "apush", "ap united states history"),
        Course("AP US Government", "ap gov", "ap united states government and politics"),
        Course("AP Comparative Government and Politics", "ap comp gov", "ap gov comparative"),
        Course("AP Macroeconomics", "ap macro", "ap economics"),
        Course("AP Microeconomics", "ap micro", "ap economics"),
        Course("AP Psychology", "ap psych"),
        Course("AP Human Geography", "ap hug", "aphg"),
        Course("AP European History", "ap euro"),
        Course("AP African American Studies", "ap afam", "apaas"),

        // World Languages
        Course("Spanish 1"),
        Course("Spanish 2"),
        Course("Spanish 3"),
        Course("Spanish 4"),
        Course("Spanish 2-3"),
        Course("Spanish 3-4"),
        Course("Intermediate Spanish Language Arts"),
        Course("Advanced Spanish Conversation and Culture"),
        Course("AP Spanish Language and Culture", "ap spanish lang"),
        Course("AP Spanish Literature and Culture", "ap spanish lit"),
        Course("French 1"),
        Course("French 2"),
        Course("French 3"),
        Course("AP French Language"),
        Course("Mandarin Chinese 1", "chinese 1"),
        Course("Mandarin Chinese 2", "chinese 2"),
        Course("Mandarin Chinese 3", "chinese 3"),
        Course("Mandarin Chinese 4", "chinese 4"),
        Course("Intermediate Mandarin Chinese Language Arts"),
        Course("Chinese Literature, Media and Culture"),
        Course("AP Chinese Language and Culture", "ap mandarin"),
        Course("German 1"),
        Course("German 2"),
        Course("German 3"),
        Course("AP German Language and Culture"),
        Course("Beginning Hebrew", "hebrew 1"),
        Course("Intermediate Hebrew", "hebrew 2"),
        Course("Advanced Hebrew", "hebrew 3"),
        Course("Latin 1"),
        Course("Latin 2"),
        Course("Latin 3"),
        Course("AP Latin"),

        // Computer Science, Engineering and Technology
        Course("Computer Programming 1", "cs 1", "comp sci", "computer science", "coding"),
        Course("Computer Programming 2", "cs 2", "comp sci", "computer science", "coding"),
        Course("AP Computer Science A", "ap cs", "apcsa", "ap comp sci a", "csa", "computer science"),
        Course("AP Computer Science Principles", "ap cs", "apcsp", "ap comp sci principles", "csp", "computer science"),
        Course("Computer Science Algorithms", "cs algorithms", "algo"),
        Course("AP Cybersecurity", "ap cyber"),
        Course("Mobile App Development", "app dev"),
        Course("Web Development 1", "web dev 1"),
        Course("Web Development 2", "web dev 2"),
        Course("Game Development 1", "game dev 1"),
        Course("Game Development 2", "game dev 2"),
        Course("Game Development 3", "game dev 3"),
        Course("Introduction to Engineering Design", "ied", "pltw"),
        Course("Principles of Engineering", "poe", "pltw"),
        Course("Civil Engineering and Architecture", "cea", "pltw"),
        Course("Electrical Engineering", "pltw"),
        Course("Computer Integrated Manufacturing", "cim", "pltw"),
        Course("Engineering Design and Development", "edd", "pltw"),
        Course("Architectural Design"),
        Course("Advanced Architectural Design"),
        Course("Motion Graphics and Visual Effects", "vfx"),
        Course("Video Editing and Production"),
        Course("Print Media 1"),
        Course("Print Media 2"),

        // Physical Education, Health and Driver Education
        Course("PE", "physical education", "phys ed", "gym", "choice pe"),
        Course("Health", "health education"),
        Course("Early Bird PE", "early bird"),
        Course("Freshman Fitness", "foundational fitness", "pe"),
        Course("Adventure Education", "pe"),
        Course("PE Leadership Training", "physical education leadership"),
        Course("Senior Leadership", "pe"),
        Course("Pool Leadership", "pe"),
        Course("Alternative PE", "alternative physical education"),
        Course("Applied Health"),
        Course("Driver Education", "drivers ed", "driver ed"),

        // Business
        Course("Introduction to Business", "intro to business", "business"),
        Course("Personal Finance"),
        Course("Marketing"),
        Course("Entrepreneurship"),
        Course("Entrepreneurial Tactics"),
        Course("Accounting 1"),
        Course("Accounting 2"),
        Course("Advanced Accounting"),
        Course("Investment Management", "investing"),
        Course("Business Law"),
        Course("Business Applications and Technology 1", "bat 1"),
        Course("Business Applications and Technology 2", "bat 2"),
        Course("AP Business with Personal Finance"),

        // Family and Consumer Sciences
        Course("Food and Nutrition", "foods"),
        Course("Food Preparation", "cooking"),
        Course("Gourmet Foods", "cooking"),
        Course("Clothing and Design 1", "fashion"),
        Course("Clothing and Design 2", "fashion"),
        Course("Business of Fashion and Design"),
        Course("Interior Design"),
        Course("Human Growth and Development", "child development"),
        Course("Teaching Young Children 1"),
        Course("Teaching Young Children 2"),
        Course("Leadership for Life"),

        // Fine Arts
        Course("Art and Design"),
        Course("Drawing"),
        Course("Painting"),
        Course("Ceramics", "pottery"),
        Course("Metals", "jewelry"),
        Course("Advanced Drawing and Painting"),
        Course("Advanced Ceramics and Metals"),
        Course("Photography 1"),
        Course("Photography 2"),
        Course("Advanced Photography and Digital Design"),
        Course("Digital Art and Design 1"),
        Course("Digital Art and Design 2"),
        Course("2D Animation"),
        Course("3D Animation"),
        Course("AP Art: Drawing, 2D and 3D Design", "ap studio art", "ap art and design"),
        Course("AP Photography and Digital Design"),
        Course("AP Art History", "apah"),
        Course("Freshman Band", "band"),
        Course("Symphonic Band", "band"),
        Course("Wind Symphony", "band"),
        Course("Wind Ensemble", "band"),
        Course("Stevenson Singers", "choir"),
        Course("Advanced Chorus", "choir"),
        Course("Patriot Singers", "choir"),
        Course("Stevenson Orchestra"),
        Course("Concert Orchestra"),
        Course("Symphonic Orchestra"),
        Course("Patriot Orchestra"),
        Course("Guitar 1"),
        Course("Guitar 2"),
        Course("Patriot Guitar Ensemble"),
        Course("Piano 1"),
        Course("Music Production 1"),
        Course("Music Production 2"),
        Course("Advanced Music Production"),
        Course("AP Music Theory"),
        Course("Dance 1"),
        Course("Dance 2"),
        Course("Dance 3"),
        Course("Dance 4"),
        Course("Concert Dance"),
        Course("Jazz Fusion", "jazz dance"),
        Course("Technical Skills", "technical dance"),
        Course("Dance Leadership"),
        Course("Acting 1", "theatre", "theater", "drama"),
        Course("Acting 2", "theatre", "theater", "drama"),
        Course("Acting 3", "theatre", "theater", "drama"),
        Course("Acting 4", "theatre", "theater", "drama"),
        Course("Advanced Acting", "theatre", "theater", "drama"),
        Course("Entertainment Production and Design", "stagecraft", "tech theatre", "tech theater"),
        Course("Theatre Leadership", "theater leadership"),
        Course("Leadership in Theatre Studies", "theater"),

        // Support
        Course("Guided Study"),
        Course("Mentor Skills"),
        Course("Study Skills"),
    ]
}
