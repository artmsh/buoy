import Foundation

public enum Catalog {
    static let percent = FieldKind.slider(min: 0, max: 100, step: 5, low: "0", high: "100")
    static func zeroToTen(_ low: String, _ high: String) -> FieldKind {
        .slider(min: 0, max: 10, step: 1, low: low, high: high)
    }

    // MARK: Daily check-in

    public static let checkin = FormDefinition(
        id: "checkin", title: "Daily check-in", subtitle: "Mood, energy, sleep",
        intro: "Thirty seconds. Go with your first answer.",
        category: .checkin, symbol: "sun.horizon", minutes: 1, cadenceDays: 1,
        fields: [
            Field("mood", "Mood right now", zeroToTen("rough", "great")),
            Field("energy", "Energy", zeroToTen("drained", "full")),
            Field("anxiety", "Tension or worry", zeroToTen("calm", "on edge")),
            Field("sleep", "Hours slept last night", optional: true, .slider(min: 0, max: 12, step: 0.5, low: "0", high: "12")),
            Field("emotions", "What's in the mix", optional: true, .tags(
                ["calm", "content", "joyful", "proud", "grateful", "hopeful", "tired", "sad", "anxious", "irritable",
                 "lonely", "guilty", "ashamed", "overwhelmed", "numb"], allowCustom: true)),
            Field("note", "One line about today", optional: true, .text(multiline: false, placeholder: "Anything worth remembering")),
        ],
        scoring: nil)

    // MARK: Standard scales (PHQ-9, GAD-7: public domain; WHO-5: free to use)

    static let frequency = FieldKind.scale([
        ScaleOption("Not at all", 0), ScaleOption("Several days", 1),
        ScaleOption("More than half the days", 2), ScaleOption("Nearly every day", 3),
    ])

    public static let phq9 = FormDefinition(
        id: "phq9", title: "PHQ-9", subtitle: "Depression symptoms, last two weeks",
        intro: "Over the last two weeks, how often have you been bothered by any of the following problems?",
        category: .scale, symbol: "cloud.sun", minutes: 2, cadenceDays: 7,
        fields: [
            Field("q1", "Little interest or pleasure in doing things", frequency),
            Field("q2", "Feeling down, depressed, or hopeless", frequency),
            Field("q3", "Trouble falling or staying asleep, or sleeping too much", frequency),
            Field("q4", "Feeling tired or having little energy", frequency),
            Field("q5", "Poor appetite or overeating", frequency),
            Field("q6", "Feeling bad about yourself, or that you are a failure or have let yourself or your family down", frequency),
            Field("q7", "Trouble concentrating on things, such as reading the newspaper or watching television", frequency),
            Field("q8", "Moving or speaking so slowly that other people could have noticed. Or the opposite: being so fidgety or restless that you have been moving around a lot more than usual", frequency),
            Field("q9", "Thoughts that you would be better off dead, or of hurting yourself in some way", frequency),
        ],
        scoring: Scoring(
            fieldIDs: (1...9).map { "q\($0)" }, multiplier: 1, maxScore: 27, higherIsBetter: false,
            bands: [
                Band(upTo: 4, label: "minimal", note: "Few or no symptoms in the last two weeks."),
                Band(upTo: 9, label: "mild", note: "Some symptoms. Daily practice is a good fit here; watch the trend."),
                Band(upTo: 14, label: "moderate", note: "Enough to weigh on daily life. Keep practising, and consider talking it over with a clinician."),
                Band(upTo: 19, label: "moderately severe", note: "A heavy load. A professional assessment is worth arranging alongside your practice here."),
                Band(upTo: 27, label: "severe", note: "This is a lot to carry alone. Please arrange a professional assessment soon."),
            ]))

    public static let gad7 = FormDefinition(
        id: "gad7", title: "GAD-7", subtitle: "Anxiety symptoms, last two weeks",
        intro: "Over the last two weeks, how often have you been bothered by the following problems?",
        category: .scale, symbol: "wind", minutes: 2, cadenceDays: 7,
        fields: [
            Field("q1", "Feeling nervous, anxious, or on edge", frequency),
            Field("q2", "Not being able to stop or control worrying", frequency),
            Field("q3", "Worrying too much about different things", frequency),
            Field("q4", "Trouble relaxing", frequency),
            Field("q5", "Being so restless that it is hard to sit still", frequency),
            Field("q6", "Becoming easily annoyed or irritable", frequency),
            Field("q7", "Feeling afraid, as if something awful might happen", frequency),
        ],
        scoring: Scoring(
            fieldIDs: (1...7).map { "q\($0)" }, multiplier: 1, maxScore: 21, higherIsBetter: false,
            bands: [
                Band(upTo: 4, label: "minimal", note: "Little anxiety in the last two weeks."),
                Band(upTo: 9, label: "mild", note: "Some anxiety. Worth tracking and practising with."),
                Band(upTo: 14, label: "moderate", note: "Anxiety is getting in the way. Consider talking it over with a clinician."),
                Band(upTo: 21, label: "severe", note: "A high level of anxiety. A professional assessment is worth arranging."),
            ]))

    static let who5Scale = FieldKind.scale([
        ScaleOption("At no time", 0), ScaleOption("Some of the time", 1), ScaleOption("Less than half of the time", 2),
        ScaleOption("More than half of the time", 3), ScaleOption("Most of the time", 4), ScaleOption("All of the time", 5),
    ])

    public static let who5 = FormDefinition(
        id: "who5", title: "WHO-5", subtitle: "Well-being, last two weeks",
        intro: "For each statement, choose the answer closest to how you have been feeling over the last two weeks.",
        category: .scale, symbol: "leaf", minutes: 1, cadenceDays: 7,
        fields: [
            Field("q1", "I have felt cheerful and in good spirits", who5Scale),
            Field("q2", "I have felt calm and relaxed", who5Scale),
            Field("q3", "I have felt active and vigorous", who5Scale),
            Field("q4", "I woke up feeling fresh and rested", who5Scale),
            Field("q5", "My daily life has been filled with things that interest me", who5Scale),
        ],
        scoring: Scoring(
            fieldIDs: (1...5).map { "q\($0)" }, multiplier: 4, maxScore: 100, higherIsBetter: true,
            bands: [
                Band(upTo: 28, label: "low", note: "Well-being is low. Worth a professional conversation as well as practice here."),
                Band(upTo: 50, label: "reduced", note: "Below the usual cut-off of 50. A good moment to add small pleasant and meaningful activities."),
                Band(upTo: 75, label: "fair", note: "A workable baseline with room to grow."),
                Band(upTo: 100, label: "good", note: "A solid level of well-being. Note what is keeping it there."),
            ]))

    // MARK: Intake

    public static let intake = FormDefinition(
        id: "intake", title: "About you", subtitle: "What your companion should know",
        intro: "Everything here is optional except your name. Short answers are fine, and you can redo this whenever things change.",
        category: .intake, symbol: "person.text.rectangle", minutes: 6, cadenceDays: nil,
        fields: [
            Field("name", "What should I call you?", .text(multiline: false, placeholder: "Name or nickname")),
            Field("goals", "What would feeling better look like in three months?", help: "Concrete beats grand: what would you be doing that you aren't doing now?", optional: true, .text(multiline: true, placeholder: "")),
            Field("struggles", "What gets in the way most", optional: true, .tags(
                ["low mood", "anxiety or worry", "procrastination", "self-criticism", "perfectionism", "anger or irritability",
                 "relationship stress", "work stress or burnout", "sleep", "loneliness", "low motivation", "health worries"],
                allowCustom: true)),
            Field("triggers", "Situations that reliably knock you off balance", optional: true, .text(multiline: true, placeholder: "")),
            Field("thoughts", "Thoughts that show up when you're down, in your own words", optional: true, .text(multiline: true, placeholder: "")),
            Field("helps", "What has helped before, even a little", optional: true, .text(multiline: true, placeholder: "")),
            Field("enjoy", "Things you enjoy, or used to enjoy", help: "Used for activity planning.", optional: true, .text(multiline: true, placeholder: "")),
            Field("values", "What matters most to you", help: "People, causes, kinds of work, ways of being.", optional: true, .text(multiline: true, placeholder: "")),
            Field("support", "Who is in your corner", optional: true, .text(multiline: true, placeholder: "")),
            Field("routine", "A typical week: sleep, movement, caffeine, alcohol", optional: true, .text(multiline: true, placeholder: "")),
            Field("care", "Current therapy, medication or diagnoses", help: "Only what you want to share.", optional: true, .text(multiline: true, placeholder: "")),
            Field("style", "How should I talk with you", optional: true, .tags(
                ["gentle", "direct", "playful", "scientific", "challenge me", "brief"], allowCustom: false)),
            Field("experience", "How familiar are you with CBT?", optional: true, .scale([
                ScaleOption("New to it", 0), ScaleOption("Read a bit", 1), ScaleOption("Practised before", 2), ScaleOption("Know it well", 3),
            ])),
            Field("language", "Language you want to talk in", optional: true, .text(multiline: false, placeholder: "English, Українська, …")),
            Field("when", "When you plan to practise", optional: true, .tags(["morning", "midday", "evening"], allowCustom: false)),
        ],
        scoring: nil)

    // MARK: Worksheets

    public static let thoughtRecord = FormDefinition(
        id: "thought-record", title: "Thought record", subtitle: "Catch a thought, name the distortion, answer it",
        intro: "Pick one specific moment. Write the thoughts word for word, as they sounded in your head, then answer each one the way you would answer a friend.",
        category: .worksheet, symbol: "text.bubble", minutes: 8, cadenceDays: nil,
        fields: [
            Field("situation", "What happened", help: "Where, when, who. Facts a camera would record.", .text(multiline: true, placeholder: "")),
            Field("emotions", "Emotions", help: "Rate each before you start. Come back for the “after” at the end.", .rows([
                Field("emotion", "Emotion", .text(multiline: false, placeholder: "sad, anxious, angry…")),
                Field("before", "Before, %", percent),
                Field("after", "After, %", optional: true, percent),
            ], noun: "emotion")),
            Field("thoughts", "Automatic thoughts", .rows([
                Field("thought", "Thought", .text(multiline: true, placeholder: "Exactly as it sounded")),
                Field("belief", "Belief, %", percent),
                Field("distortions", "Distortions", optional: true, .tags(Distortions.names, allowCustom: false)),
                Field("response", "Rational response", .text(multiline: true, placeholder: "Realistic and kind, something you can actually believe")),
                Field("beliefAfter", "Belief now, %", optional: true, percent),
            ], noun: "thought")),
        ],
        scoring: nil)

    public static let pleasurePredicting = FormDefinition(
        id: "pleasure-predicting", title: "Pleasure predicting", subtitle: "Test what you expect to enjoy",
        intro: "Plan a few activities and predict how satisfying each will be. Afterwards, reopen this sheet from its history and record what it was actually like. The gap between the two columns is the finding.",
        category: .worksheet, symbol: "chart.bar.xaxis", minutes: 4, cadenceDays: nil,
        fields: [
            Field("activities", "Activities", .rows([
                Field("activity", "Activity", .text(multiline: false, placeholder: "Walk by the river")),
                Field("with", "With whom", optional: true, .text(multiline: false, placeholder: "alone, a friend…")),
                Field("predicted", "Predicted satisfaction, %", percent),
                Field("actual", "Actual satisfaction, %", optional: true, percent),
            ], noun: "activity")),
            Field("finding", "What the numbers say", optional: true, .text(multiline: true, placeholder: "Fill in once you have the actual ratings")),
        ],
        scoring: nil)

    public static let activityLog = FormDefinition(
        id: "activity-log", title: "Mastery and pleasure log", subtitle: "Rate what you did today",
        intro: "List what you did today. Rate each for mastery (a sense of accomplishment) and pleasure, 0 to 5. Low days usually contain more of both than memory admits.",
        category: .worksheet, symbol: "list.bullet.clipboard", minutes: 4, cadenceDays: nil,
        fields: [
            Field("activities", "Today", .rows([
                Field("activity", "Activity", .text(multiline: false, placeholder: "Made breakfast")),
                Field("mastery", "Mastery", .slider(min: 0, max: 5, step: 1, low: "0", high: "5")),
                Field("pleasure", "Pleasure", .slider(min: 0, max: 5, step: 1, low: "0", high: "5")),
            ], noun: "activity")),
            Field("tomorrow", "One thing to schedule tomorrow", optional: true, .text(multiline: false, placeholder: "")),
        ],
        scoring: nil)

    public static let costBenefit = FormDefinition(
        id: "cost-benefit", title: "Cost–benefit analysis", subtitle: "Weigh a belief or a habit",
        intro: "Choose a belief (“I must never make mistakes”) or a habit. List what it gives you and what it costs you, then split 100 points between the two sides.",
        category: .worksheet, symbol: "scalemass", minutes: 6, cadenceDays: nil,
        fields: [
            Field("subject", "The belief or habit", .text(multiline: false, placeholder: "")),
            Field("advantages", "Advantages of holding it", .text(multiline: true, placeholder: "One per line")),
            Field("disadvantages", "Disadvantages of holding it", .text(multiline: true, placeholder: "One per line")),
            Field("weight", "Points for the advantages, out of 100", help: "The rest go to the disadvantages.", percent),
            Field("revised", "A revised version you could live with", optional: true, .text(multiline: true, placeholder: "")),
        ],
        scoring: nil)

    public static let smallSteps = FormDefinition(
        id: "small-steps", title: "Small steps", subtitle: "Break a task you keep putting off",
        intro: "Take the task you are avoiding and cut it into steps of fifteen minutes or less. Predict how hard each will be, do the first one, then record how hard it really was.",
        category: .worksheet, symbol: "figure.stairs", minutes: 5, cadenceDays: nil,
        fields: [
            Field("task", "The task", .text(multiline: false, placeholder: "")),
            Field("steps", "Steps", .rows([
                Field("step", "Step", .text(multiline: false, placeholder: "Open the document and write the title")),
                Field("predicted", "Predicted difficulty, %", percent),
                Field("actual", "Actual difficulty, %", optional: true, percent),
                Field("satisfaction", "Satisfaction after, %", optional: true, percent),
            ], noun: "step")),
        ],
        scoring: nil)

    public static let goodThings = FormDefinition(
        id: "good-things", title: "Three good things", subtitle: "What went right, and your part in it",
        intro: "Name up to three things that went well today, however small, and why each one happened.",
        category: .worksheet, symbol: "sparkles", minutes: 3, cadenceDays: nil,
        fields: [
            Field("things", "Good things", .rows([
                Field("what", "What went well", .text(multiline: false, placeholder: "")),
                Field("why", "Why it happened", optional: true, .text(multiline: false, placeholder: "Your part in it")),
            ], noun: "good thing")),
        ],
        scoring: nil)

    public static let breathing = FormDefinition(
        id: "breathing", title: "Slow breathing", subtitle: "Two minutes, longer out-breath",
        intro: "", category: .hidden, symbol: "lungs", minutes: 2, cadenceDays: nil,
        fields: [Field("cycles", "Breath cycles", .slider(min: 0, max: 60, step: 1, low: "0", high: "60"))],
        scoring: nil)

    /// A letter to your future self; surfaces again once `days` have passed.
    public static let bottle = FormDefinition(
        id: "bottle", title: "Message in a bottle", subtitle: "A note to the you of some weeks from now",
        intro: "Write to yourself as you would to a friend you believe in. The sea will bring it back when the time is up.",
        category: .hidden, symbol: "envelope", minutes: 4, cadenceDays: nil,
        fields: [
            Field("letter", "Your note", .text(multiline: true, placeholder: "Dear future me…")),
            Field("days", "Deliver after, days", .slider(min: 1, max: 90, step: 1, low: "1", high: "90")),
        ],
        scoring: nil)

    public static let scales = [who5, phq9, gad7]
    public static let worksheets = [thoughtRecord, pleasurePredicting, activityLog, costBenefit, smallSteps, goodThings]
    public static let all = [checkin, intake] + scales + worksheets + [breathing, bottle]

    public static func form(_ id: String) -> FormDefinition? { all.first { $0.id == id } }
}
