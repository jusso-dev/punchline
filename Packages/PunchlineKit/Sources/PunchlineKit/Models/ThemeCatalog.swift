import Foundation

public struct JokeThemeDefinition: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let symbolName: String
    public let accentName: String
    public let conceptDescription: String
    public let keywords: [String]

    public init(
        name: String,
        symbolName: String,
        accentName: String,
        conceptDescription: String,
        keywords: [String]
    ) {
        self.id = name
        self.name = name
        self.symbolName = symbolName
        self.accentName = accentName
        self.conceptDescription = conceptDescription
        self.keywords = keywords
    }
}

public enum ThemeCatalog {
    public static let all: [JokeThemeDefinition] = [
        JokeThemeDefinition(
            name: "Pub & Cheeky",
            symbolName: "mug.fill",
            accentName: "amber",
            conceptDescription: "pub bar aussie mates cheeky adult yarn bloke beer drinking hotel classic story",
            keywords: ["pub", "bar", "beer", "bloke", "mate", "paddy", "mick", "aussie", "cheeky", "hotel", "pint", "guinness", "barman"]
        ),
        JokeThemeDefinition(
            name: "Dark Humor",
            symbolName: "moon.stars.fill",
            accentName: "purple",
            conceptDescription: "dark twist morbid edgy cemetery funeral shovel unexpected ending",
            keywords: ["dark", "cemetery", "dead", "killed", "buried", "funeral", "cannibal", "twist"]
        ),
        JokeThemeDefinition(
            name: "Dad Jokes",
            symbolName: "mustache",
            accentName: "orange",
            conceptDescription: "dad jokes cheesy groaners family wholesome corny pun humor",
            keywords: ["dad", "groan", "cheesy", "corny", "hi hungry", "wholesome", "classic"]
        ),
        JokeThemeDefinition(
            name: "Work & Office",
            symbolName: "briefcase.fill",
            accentName: "blue",
            conceptDescription: "workplace office boss manager meeting email spreadsheet salary career coworker corporate job",
            keywords: ["work", "office", "boss", "meeting", "email", "spreadsheet", "job", "coworker", "monday", "zoom", "salary", "resume", "corporate", "hr"]
        ),
        JokeThemeDefinition(
            name: "Animals",
            symbolName: "pawprint.fill",
            accentName: "green",
            conceptDescription: "animals pets dog cat horse cow duck bear penguin fish bird zoo wildlife",
            keywords: ["dog", "cat", "horse", "cow", "duck", "chicken", "bear", "fish", "bird", "penguin", "elephant", "pet", "bark", "meow", "zoo", "animal"]
        ),
        JokeThemeDefinition(
            name: "Tech & Coding",
            symbolName: "chevron.left.forwardslash.chevron.right",
            accentName: "indigo",
            conceptDescription: "programming software developer computer bug code wifi internet ai phone app server database",
            keywords: ["code", "coding", "programmer", "developer", "bug", "computer", "software", "wifi", "internet", "ai", "server", "database", "git", "python", "swift", "keyboard", "tech", "binary"]
        ),
        JokeThemeDefinition(
            name: "Food & Drink",
            symbolName: "fork.knife",
            accentName: "amber",
            conceptDescription: "food coffee restaurant bar pizza cheese bread fruit cooking chef dinner wine beer kitchen",
            keywords: ["food", "coffee", "restaurant", "waiter", "bar", "bartender", "pizza", "cheese", "bread", "egg", "banana", "tomato", "chef", "kitchen", "dinner", "beer", "wine", "drink"]
        ),
        JokeThemeDefinition(
            name: "Relationships",
            symbolName: "heart.fill",
            accentName: "pink",
            conceptDescription: "dating marriage spouse wife husband partner wedding romance couple love breakup",
            keywords: ["wife", "husband", "marriage", "wedding", "dating", "date", "partner", "couple", "love", "romance", "boyfriend", "girlfriend", "ex", "anniversary"]
        ),
        JokeThemeDefinition(
            name: "Travel",
            symbolName: "airplane",
            accentName: "teal",
            conceptDescription: "travel vacation airport flight hotel road trip luggage passport driving car train",
            keywords: ["travel", "flight", "airport", "plane", "hotel", "vacation", "luggage", "passport", "road", "car", "traffic", "train", "pilot", "tourist"]
        ),
        JokeThemeDefinition(
            name: "Wordplay & Puns",
            symbolName: "textformat.abc",
            accentName: "purple",
            conceptDescription: "pun wordplay double meaning grammar spelling language vocabulary homophone riddle",
            keywords: ["pun", "wordplay", "grammar", "spell", "letter", "alphabet", "dictionary", "riddle", "rhyme", "literal"]
        ),
        JokeThemeDefinition(
            name: "Family",
            symbolName: "figure.2.and.child.holdinghands",
            accentName: "orange",
            conceptDescription: "parents kids children mom dad sibling brother sister grandpa grandma parenting",
            keywords: ["mom", "mother", "father", "kid", "kids", "child", "children", "son", "daughter", "brother", "sister", "grandpa", "grandma", "parent", "family"]
        ),
        JokeThemeDefinition(
            name: "Science & Nerdy",
            symbolName: "atom",
            accentName: "blue",
            conceptDescription: "science physics math chemistry biology space astronomy doctor hospital medicine atoms",
            keywords: ["atom", "physics", "math", "chemistry", "science", "doctor", "hospital", "space", "planet", "gravity", "geometry", "statistic", "neuron", "dna"]
        ),
        JokeThemeDefinition(
            name: "Observational",
            symbolName: "eyes",
            accentName: "teal",
            conceptDescription: "everyday life relatable standup comedy adulting sleep gym grocery shopping aging",
            keywords: ["sleep", "gym", "adulting", "grocery", "shopping", "neighbor", "weather", "aging", "alarm", "laundry", "procrastination", "couch", "relatable"]
        ),
        JokeThemeDefinition(
            name: "One-Liners",
            symbolName: "bolt.fill",
            accentName: "amber",
            conceptDescription: "short crisp punchy one-liner witty zinger fast laugh",
            keywords: ["short", "quick", "witty", "one-liner", "zinger"]
        ),
        JokeThemeDefinition(
            name: "Clean / Kid-Friendly",
            symbolName: "sun.max.fill",
            accentName: "green",
            conceptDescription: "clean family friendly pg wholesome kids school safe for work",
            keywords: ["clean", "kids", "school", "wholesome", "pg", "safe"]
        ),
        JokeThemeDefinition(
            name: "Sports & Fitness",
            symbolName: "figure.run",
            accentName: "red",
            conceptDescription: "sports gym workout running golf tennis football basketball soccer baseball coach",
            keywords: ["sport", "golf", "tennis", "football", "basketball", "soccer", "baseball", "gym", "workout", "run", "running", "coach", "marathon"]
        )
    ]

    public static func definition(named name: String) -> JokeThemeDefinition? {
        all.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    public static func symbol(for themeName: String) -> String {
        definition(named: themeName)?.symbolName ?? "sparkles"
    }

    public static func accent(for themeName: String) -> String {
        definition(named: themeName)?.accentName ?? "indigo"
    }
}
