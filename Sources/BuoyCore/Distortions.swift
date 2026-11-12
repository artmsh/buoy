import Foundation

/// The ten classic cognitive distortions, described in our own words, each with
/// the sea creature that stands for it in the bestiary.
public struct Distortion: Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var definition: String
    public var example: String
    public var antidote: String
    public var creature: String
    public var emoji: String
    public var lore: String
}

public enum Distortions {
    public static let all: [Distortion] = [
        Distortion(
            id: "all-or-nothing", name: "All-or-nothing thinking",
            definition: "Sorting things into two bins, perfect or worthless, with nothing allowed in between.",
            example: "“I stumbled over one answer, so the whole interview was a disaster.”",
            antidote: "Rate it on a 0–100 scale instead of pass/fail. Most of life lands somewhere between 30 and 80.",
            creature: "The Binary Crab", emoji: "🦀",
            lore: "Walks only left or only right and insists there is no forward. Offer it a number line and it gets confused, then curious."),
        Distortion(
            id: "overgeneralization", name: "Overgeneralization",
            definition: "Taking one event and stretching it into a rule about always, never, everyone or nothing.",
            example: "“She didn't text back. Nobody ever wants to talk to me.”",
            antidote: "Count the actual cases. Swap “always” and “never” for “this time” and see whether the sentence still holds.",
            creature: "The Always-Never Octopus", emoji: "🐙",
            lore: "Touches one pebble with one arm and reports on the entire seabed with the other seven."),
        Distortion(
            id: "mental-filter", name: "Mental filter",
            definition: "Picking out one negative detail and looking at the whole day through it.",
            example: "“The review had nine kind comments and one criticism. I keep rereading the criticism.”",
            antidote: "Write down the full list of what happened, then ask what a fair summary of the whole list would be.",
            creature: "The Gloom Oyster", emoji: "🦪",
            lore: "Filters an entire ocean and keeps only the single grain of grit. Patient attention turns that grit into something else."),
        Distortion(
            id: "discounting-positive", name: "Discounting the positive",
            definition: "Explaining away good things so they don't count: luck, politeness, anyone could have done it.",
            example: "“They only said they liked it to be nice.”",
            antidote: "Apply the same standard of evidence to good news that you apply to bad news.",
            creature: "The Shrug Shrimp", emoji: "🦐",
            lore: "Hands every compliment straight back. Can be trained to hold one for ten whole seconds."),
        Distortion(
            id: "jumping-to-conclusions", name: "Jumping to conclusions",
            definition: "Deciding you know what others think (mind reading) or how things will turn out (fortune telling) without checking.",
            example: "“He looked at his phone, so he thinks I'm boring.” “I'll freeze up, I just know it.”",
            antidote: "Treat the thought as a prediction and test it: ask the person, or run a small experiment and compare.",
            creature: "The Fortune Squid", emoji: "🦑",
            lore: "Squirts a cloud of ink, then reads the future in it. The ink clears in about a minute if nobody stirs."),
        Distortion(
            id: "magnification", name: "Magnification and minimization",
            definition: "Blowing up mistakes and threats while shrinking strengths and resources. Catastrophizing lives here.",
            example: "“I sent the wrong file. My career is over.”",
            antidote: "Ask: what is the most likely outcome, and how much will this matter in a week, a month, a year?",
            creature: "The Puffer", emoji: "🐡",
            lore: "Triples in size at the first ripple. Looks fearsome, floats away gently once the water is calm."),
        Distortion(
            id: "emotional-reasoning", name: "Emotional reasoning",
            definition: "Treating a feeling as proof: I feel it, therefore it is true.",
            example: "“I feel like a fraud, so I must be one.”",
            antidote: "Feelings are real data about your state, weak data about the world. List the evidence a stranger could verify.",
            creature: "The Mood Jelly", emoji: "🪼",
            lore: "Drifts wherever the current of the moment goes and calls that navigation."),
        Distortion(
            id: "should-statements", name: "Should statements",
            definition: "Running yourself or others with rigid shoulds, musts and oughts, then paying in guilt or resentment.",
            example: "“I should never need help.” “People ought to notice when I'm tired.”",
            antidote: "Rewrite the sentence with “I would prefer” or “it would be nice if” and notice what happens to the pressure.",
            creature: "The Should Shark", emoji: "🦈",
            lore: "Believes it must keep swimming or else. Rarely asks: or else what, exactly?"),
        Distortion(
            id: "labeling", name: "Labeling",
            definition: "Turning one behaviour into an identity: not “I made a mistake” but “I am a loser”.",
            example: "“I forgot the meeting. I'm such an idiot.”",
            antidote: "Describe the specific act, with a verb and a date. A person is too large to fit under one noun.",
            creature: "The Label Limpet", emoji: "🐚",
            lore: "Sticks a one-word tag on whatever passes. Peels off easily when you ask for the specifics."),
        Distortion(
            id: "personalization", name: "Personalization and blame",
            definition: "Taking full responsibility for something you only partly control, or putting it all on someone else.",
            example: "“My son failed the exam. I'm a terrible parent.”",
            antidote: "Draw the responsibility pie: list every contributing factor and give each a fair slice.",
            creature: "The Carry-It-All Turtle", emoji: "🐢",
            lore: "Carries the whole reef on its shell and apologises for the weather. Travels faster after sharing out the load."),
    ]

    public static func byID(_ id: String) -> Distortion? { all.first { $0.id == id } }
    public static func byName(_ name: String) -> Distortion? { all.first { $0.name == name } }
    public static var names: [String] { all.map(\.name) }
}

// MARK: - Knowledge quiz

public struct KnowledgeItem: Sendable, Identifiable, Hashable, Codable {
    public var id: String
    public var prompt: String
    public var options: [String]
    public var correctIndex: Int
    public var explanation: String
    /// Distortion id when the item is about one; otherwise a free topic label.
    public var topic: String

    public init(id: String, prompt: String, options: [String], correctIndex: Int, explanation: String, topic: String) {
        self.id = id
        self.prompt = prompt
        self.options = options
        self.correctIndex = correctIndex
        self.explanation = explanation
        self.topic = topic
    }
}

public enum SpotQuiz {
    struct Seed: Sendable {
        var thought: String
        var answer: String
        /// Other distortions that arguably fit; never offered as distractors.
        var alsoFits: [String] = []
        var why: String
    }

    static let bank: [Seed] = [
        Seed(thought: "“I ate one biscuit, so the diet is ruined. Might as well finish the pack.”", answer: "all-or-nothing",
             why: "One biscuit flips the whole effort from success to failure, with no middle ground."),
        Seed(thought: "“If the talk isn't flawless, there was no point giving it.”", answer: "all-or-nothing", alsoFits: ["should-statements"],
             why: "Flawless or pointless are the only two outcomes allowed."),
        Seed(thought: "“I got a B. I failed.”", answer: "all-or-nothing", alsoFits: ["magnification", "discounting-positive"],
             why: "Anything short of the top grade is counted as the bottom one."),
        Seed(thought: "“This date went badly. I will always be alone.”", answer: "overgeneralization", alsoFits: ["jumping-to-conclusions", "magnification"],
             why: "A single evening is stretched into a permanent pattern."),
        Seed(thought: "“The build broke again. Nothing I write ever works.”", answer: "overgeneralization", alsoFits: ["all-or-nothing"],
             why: "“Nothing” and “ever” turn one failure into a law."),
        Seed(thought: "“He cancelled once. People always let me down.”", answer: "overgeneralization",
             why: "One cancellation becomes a rule about everyone, every time."),
        Seed(thought: "“The party was lovely, but I can't stop thinking about the joke that fell flat.”", answer: "mental-filter",
             why: "One awkward moment colours the memory of the whole evening."),
        Seed(thought: "“My manager praised the launch and mentioned one typo. All I remember is the typo.”", answer: "mental-filter", alsoFits: ["discounting-positive"],
             why: "Attention locks onto the single negative detail."),
        Seed(thought: "“The whole holiday is spoiled in my memory because of that one rainy afternoon.”", answer: "mental-filter", alsoFits: ["overgeneralization"],
             why: "One bad stretch is used as the lens for everything else."),
        Seed(thought: "“I passed, but the exam was easy this year, so it doesn't count.”", answer: "discounting-positive",
             why: "The success is explained away until nothing is left of it."),
        Seed(thought: "“She thanked me, but she's just being polite.”", answer: "discounting-positive", alsoFits: ["jumping-to-conclusions"],
             why: "A positive signal is reclassified as meaningless."),
        Seed(thought: "“Sure, I finished the marathon, but lots of people do.”", answer: "discounting-positive", alsoFits: ["magnification"],
             why: "A real achievement is waved off as ordinary."),
        Seed(thought: "“They went quiet when I walked in. They were obviously talking about me.”", answer: "jumping-to-conclusions", alsoFits: ["personalization"],
             why: "Mind reading: a conclusion about what others think, with no check."),
        Seed(thought: "“There's no point applying. They'll reject me anyway.”", answer: "jumping-to-conclusions",
             why: "Fortune telling: the outcome is treated as known before trying."),
        Seed(thought: "“My friend hasn't replied for two hours. She must be angry with me.”", answer: "jumping-to-conclusions", alsoFits: ["personalization"],
             why: "A guess about someone's mind is taken as fact."),
        Seed(thought: "“I mispronounced a name in the meeting. Everyone will remember it forever.”", answer: "magnification", alsoFits: ["jumping-to-conclusions", "overgeneralization"],
             why: "A small slip is inflated into a lasting catastrophe."),
        Seed(thought: "“This headache is probably something serious.”", answer: "magnification", alsoFits: ["jumping-to-conclusions"],
             why: "The worst explanation is treated as the likely one."),
        Seed(thought: "“Yes, I've led three projects, but that's nothing compared with my one missed deadline.”", answer: "magnification", alsoFits: ["discounting-positive", "mental-filter"],
             why: "Strengths are shrunk and one mistake is enlarged, both at once."),
        Seed(thought: "“I feel hopeless, so my situation must really be hopeless.”", answer: "emotional-reasoning",
             why: "The feeling is offered as the evidence."),
        Seed(thought: "“I feel guilty, so I must have done something wrong.”", answer: "emotional-reasoning",
             why: "Guilt is treated as proof of wrongdoing."),
        Seed(thought: "“I'm terrified of flying, so planes must be dangerous.”", answer: "emotional-reasoning", alsoFits: ["magnification"],
             why: "The strength of the fear is taken as a measure of the risk."),
        Seed(thought: "“I should be able to handle this without getting upset.”", answer: "should-statements",
             why: "A rigid rule about how you ought to feel adds shame on top of the upset."),
        Seed(thought: "“A good friend must always be available.”", answer: "should-statements", alsoFits: ["all-or-nothing"],
             why: "“Must always” sets a rule no person can keep."),
        Seed(thought: "“He ought to know what I need without me saying it.”", answer: "should-statements", alsoFits: ["jumping-to-conclusions"],
             why: "An unspoken rule for someone else, which breeds resentment when it's broken."),
        Seed(thought: "“I snapped at the kids. I'm a horrible mother.”", answer: "labeling", alsoFits: ["all-or-nothing", "magnification"],
             why: "One act becomes a verdict on the whole person."),
        Seed(thought: "“He cut me off in traffic. What a complete jerk.”", answer: "labeling",
             why: "A stranger's single action becomes his entire identity."),
        Seed(thought: "“I lost the keys again. I'm just a useless person.”", answer: "labeling", alsoFits: ["overgeneralization"],
             why: "A noun replaces a description of what happened."),
        Seed(thought: "“The team missed the target. It's all my fault.”", answer: "personalization",
             why: "Shared responsibility is collapsed onto one person."),
        Seed(thought: "“My partner is in a bad mood. I must have caused it.”", answer: "personalization", alsoFits: ["jumping-to-conclusions"],
             why: "Someone else's state is assumed to be about you."),
        Seed(thought: "“Our marriage is struggling entirely because of her.”", answer: "personalization",
             why: "Blame, the mirror image: all the responsibility is placed on the other person."),
    ]

    /// Deterministic for a given seed so a day's quiz is stable across launches.
    /// The round is written in the interface language; the topic stays an id.
    public static func make(count: Int = 5, seed: UInt64, preferring topics: [String] = []) -> [KnowledgeItem] {
        var rng = SplitMix(seed: seed)
        var pool = bank.shuffled(using: &rng)
        // Preferred topics (weak spots) go first.
        pool = pool.filter { topics.contains($0.answer) } + pool.filter { !topics.contains($0.answer) }
        var picked: [Seed] = []
        for item in pool where picked.count < count {
            // At most two per distortion keeps a round varied.
            if picked.count(where: { $0.answer == item.answer }) < 2 { picked.append(item) }
        }
        return picked.shuffled(using: &rng).enumerated().map { index, item in
            let distractors = Distortions.all
                .filter { $0.id != item.answer && !item.alsoFits.contains($0.id) }
                .shuffled(using: &rng).prefix(3).map { tr($0.name) }
            let correct = tr(Distortions.byID(item.answer)!.name)
            let options = (distractors + [correct]).shuffled(using: &rng)
            return KnowledgeItem(
                id: "spot-\(index)", prompt: tr(item.thought), options: options,
                correctIndex: options.firstIndex(of: correct)!, explanation: tr(item.why), topic: item.answer)
        }
    }

    /// Record for a finished round. `picked[i]` is the chosen option index.
    public static func record(title: String, items: [KnowledgeItem], picked: [Int], at: Date = Date()) -> Record {
        let rows: [[String: Answer]] = zip(items, picked).map { item, choice in
            [
                "question": .text(item.prompt),
                "picked": .text(item.options.indices.contains(choice) ? item.options[choice] : ""),
                "right": .text(item.options[item.correctIndex]),
                "correct": .number(choice == item.correctIndex ? 1 : 0),
                "topic": .text(item.topic),
            ]
        }
        let correct = zip(items, picked).count { $0.correctIndex == $1 }
        return Record(
            id: IDs.make(at), form: "knowledge-quiz", at: at,
            answers: ["title": .text(title), "items": .rows(rows)],
            score: Double(correct), band: "\(correct) of \(items.count)")
    }
}

/// Small seedable generator; `SystemRandomNumberGenerator` cannot be seeded.
public struct SplitMix: RandomNumberGenerator, Sendable {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
