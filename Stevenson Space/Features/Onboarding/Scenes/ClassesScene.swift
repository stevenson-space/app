import ScheduleKit
import SwiftUI

/// The student's classes, one at a time. Each starts as a blank world with its
/// period's number; naming it collapses the world and forms it again as the
/// class's emoji, on the next note up. A tap on a subject is all it takes: the
/// next class follows by itself.
struct ClassesScene: View {
    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    private enum Field { case name, room }

    @State private var period: Int?
    // Typed text is held here and saved when it is finished with, not on every
    // keystroke: each save reloads the widgets.
    @State private var name = ""
    @State private var room = ""
    /// Whether the class on show has caught light.
    @State private var isLit = false
    /// When a subject was last tapped for a class that had none.
    @State private var pickedAt: Date?
    /// Whether the class has been up long enough for a tap to be meant for it.
    @State private var isReady = false
    @FocusState private var focus: Field?
    @AccessibilityFocusState private var isPeriodFocused: Bool

    var body: some View {
        let slots = ClassSlot.all(in: model.config, catalog: model.catalog)
        let current = slots.first { $0.period == period } ?? slots.first

        OnboardingPage(height: 0.56, turnsPages: false, holdsActions: focus == nil) { metrics in
            ZStack {
                if let current, !isLit {
                    Text(String(current.period))
                        .font(.system(size: metrics.unit * 0.15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 6)
                        .id(current.period)
                        // Waits for its world to form.
                        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.3)),
                                                removal: .opacity.animation(.easeOut(duration: 0.12))))
                        .accessibilityHidden(true)
                }
            }
            .arrives(after: 0.4)
        } words: {
            if let current {
                VStack(spacing: 14) {
                    editor(current)
                    if focus != .room {
                        suggestions(current, slots: slots)
                            .allowsHitTesting(isReady)
                    }
                    if focus == nil {
                        dots(slots, current: current)
                    }
                }
                .arrives(after: 0.35)
            }
        } actions: {
            if let current, focus == nil {
                let next = next(after: current, in: slots)
                Group {
                    Button(isLit ? (next == nil ? "Continue" : "Next class") : "I’m not sure yet") {
                        advance(to: next)
                    }
                    .buttonStyle(OnboardingPrimaryButtonStyle(isQuiet: !isLit, fillsFrom: next == nil ? nil : pickedAt,
                                                              fillTime: Self.pause))
                    .contentTransition(.opacity)
                    .allowsHitTesting(isReady)
                    if next != nil {
                        Button("Do the rest later") { advance(to: nil) }
                            .buttonStyle(OnboardingQuietButtonStyle())
                    }
                }
                .arrives(after: 0.5)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: focus == nil)
        .animation(.easeOut(duration: 0.25), value: isLit)
        .onAppear {
            guard period == nil else { return }
            // Pick up at the first class without a name.
            show(slots.first { !$0.isLit(in: model.config) } ?? slots.first)
            isPeriodFocused = true
        }
        // The keyboard has no place over the last bell, or over Home.
        .onChange(of: flow.isLeaving) { focus = nil }
        .onChange(of: focus) { old, new in
            if new != nil { pickedAt = nil }
            if new == nil, old != nil { finishTyping(slots) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { save() }
        }
        .onDisappear(perform: save)
        .task(id: pickedAt) {
            guard pickedAt != nil else { return }
            try? await Task.sleep(for: .seconds(Self.pause))
            // This scene is still here for a moment after another has taken over.
            guard !Task.isCancelled, !flow.isLeaving, flow.scene == .classes,
                  let current, let next = next(after: current, in: slots) else { return }
            advance(to: next)
        }
        .task(id: period) {
            // A tap that lands as the class changes was meant for the one before.
            isReady = false
            try? await Task.sleep(for: .seconds(0.45))
            if !Task.isCancelled { isReady = true }
        }
        .task(id: name) {
            // Light up as soon as what is being typed names a subject.
            guard focus == .name, !name.isEmpty else { return }
            try? await Task.sleep(for: .seconds(0.45))
            guard !Task.isCancelled, !flow.isLeaving, flow.scene == .classes,
                  ScheduleStyle.subjectEmoji(name) != ScheduleStyle.subjectEmoji(nil) else { return }
            light(slots)
        }
    }

    // MARK: - The class on show

    private func editor(_ slot: ClassSlot) -> some View {
        let isFree = model.config.freePeriods.contains(slot.period)
        return VStack(spacing: 4) {
            TextField("", text: $name, prompt: Text(isFree ? "Free period" : "What’s \(PeriodID.ordinal(slot.period)) period?").foregroundStyle(.white.opacity(0.68)))
                .font(.title.weight(.light))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
                .focused($focus, equals: .name)
                .accessibilityLabel("\(PeriodID.ordinal(slot.period)) period class name")
                .frame(minHeight: 44)

            let details = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 6))
            details {
                Text("\(PeriodID.ordinal(slot.period)) period · \(TimeDisplay.range(slot.start, slot.end, model.config.timeFormat))")
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.68))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isPeriodFocused)
                if !isFree {
                    TextField("", text: $room, prompt: Text("Add room").foregroundStyle(.white.opacity(0.68)))
                        .multilineTextAlignment(.center)
                        .submitLabel(.done)
                        .focused($focus, equals: .room)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(minWidth: 72, minHeight: 30)
                        .background(.white.opacity(0.13), in: .capsule)
                        .padding(.vertical, 7)
                        .contentShape(.rect)
                        .onTapGesture { focus = .room }
                        .accessibilityLabel("\(PeriodID.ordinal(slot.period)) period room")
                }
            }
            .font(.subheadline)
        }
        .tint(.white)
        .padding(.horizontal, 24)
    }

    // MARK: - Suggestions

    /// Subjects to tap: the common ones, or the ones that match as the student
    /// types. Two rows that scroll together, or one over the keyboard.
    private func suggestions(_ slot: ClassSlot, slots: [ClassSlot]) -> some View {
        let taken = Set(slots.filter { $0.period != slot.period }.compactMap { $0.name(in: model.config) })
        let matches = Subject.matching(focus == .name ? name : "")
        let rows = focus == nil && !dynamicTypeSize.isAccessibilitySize ? 2 : 1

        return ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<rows, id: \.self) { row in
                    // Lazy, because drawing every emoji at once holds up the scene.
                    LazyHStack(spacing: 8) {
                        if row == 0, focus != .name || name.isEmpty {
                            chip("Free", emoji: ScheduleStyle.emoji(for: .free, name: nil),
                                 isSelected: model.config.freePeriods.contains(slot.period)) {
                                free(slot, slots: slots)
                            }
                        }
                        if row == rows - 1, focus == nil {
                            chip("Type it", emoji: "✏️", isSelected: false) { focus = .name }
                        }
                        // The ones already used go, and the rest stay in their row.
                        let subjects = stride(from: row, to: matches.count, by: rows).map { matches[$0] }
                        ForEach(subjects.filter { !taken.contains($0) }, id: \.self) { subject in
                            chip(subject, emoji: ScheduleStyle.subjectEmoji(subject), isSelected: subject == name) {
                                moveOnSoon()
                                name = subject
                                focus = nil
                                light(slots)
                                save()
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        // Looking for another subject, so the class isn't settled yet.
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { pickedAt = nil }
        }
        .frame(minHeight: rows == 2 ? 96 : 44)
        // Each class starts again from the first subject, and each search from
        // its best match.
        .id("\(slot.period)" + (focus == .name ? " " + name : ""))
    }

    private func chip(_ title: String, emoji: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(emoji).accessibilityHidden(true)
                Text(title)
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
        }
        .buttonStyle(OnboardingChoiceStyle(isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - The day so far

    /// Every period of the day, lit as it gets a name. Tapping one goes to it.
    private func dots(_ slots: [ClassSlot], current: ClassSlot) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(UserConfig.periodRange), id: \.self) { number in
                if let slot = slots.first(where: { $0.period == number }) {
                    let isLit = slot.isLit(in: model.config)
                    Button {
                        save()
                        flow.feel.tick()
                        show(slot)
                    } label: {
                        dot(isLit ? Color(red: 0.50, green: 0.86, blue: 0.80) : .white.opacity(0.28),
                            isCurrent: slot.period == current.period)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(PeriodID.ordinal(number)) period")
                    .accessibilityValue(slot.name(in: model.config) ?? (isLit ? "Free" : "No class yet"))
                    .accessibilityAddTraits(slot.period == current.period ? .isSelected : [])
                } else {
                    // Lunch, or a period a longer class beside it has taken up.
                    let isLunch = number == model.config.lunch?.basePeriod
                    dot(isLunch ? Color(red: 0.94, green: 0.72, blue: 0.29) : .white.opacity(0.28), isCurrent: false)
                        .accessibilityElement()
                        .accessibilityLabel("\(PeriodID.ordinal(number)) period" + (isLunch ? ", lunch" : ""))
                }
            }
        }
        .frame(maxWidth: 352)
        .padding(.horizontal, 16)
    }

    private func dot(_ color: Color, isCurrent: Bool) -> some View {
        Circle()
            .fill(color)
            .frame(width: 10, height: 10)
            .overlay {
                Circle().stroke(.white, lineWidth: 1.5).padding(-4).opacity(isCurrent ? 1 : 0)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
    }

    // MARK: - Moving and saving

    /// How long a named class stays: enough to see what the light makes of it,
    /// and to stop for a room.
    private static let pause = 1.6

    /// The next class still without a name.
    private func next(after slot: ClassSlot, in slots: [ClassSlot]) -> ClassSlot? {
        slots.first { $0.period > slot.period && !$0.isLit(in: model.config) }
    }

    /// Goes on to the next class by itself, but only from one that was blank:
    /// a student who came back to change something stays there. VoiceOver and
    /// Switch Control would lose their place, so with them it waits to be told.
    private func moveOnSoon() {
        guard !voiceOver, !switchControl else { return }
        if !isLit || pickedAt != nil { pickedAt = .now }
    }

    private func advance(to next: ClassSlot?) {
        save()
        if let next {
            flow.feel.tick()
            show(next)
        } else {
            flow.go(to: .widgets)
        }
    }

    private func show(_ slot: ClassSlot?) {
        guard let slot else { return }
        focus = nil
        pickedAt = nil
        period = slot.period
        name = slot.name(in: model.config) ?? ""
        room = model.config.customization(for: .period(slot.period))?.room ?? ""
        isLit = slot.isLit(in: model.config)
        form(isLit ? .emoji(slot.emoji(in: model.config)) : .world)
    }

    /// Forms the class out of the light, if it isn't already.
    private func light(_ slots: [ClassSlot]) {
        guard let period, let typed = name.nilIfBlank else { return }
        let emoji = model.config.customization(for: .period(period))?.emoji?.nilIfBlank ?? ScheduleStyle.subjectEmoji(typed)
        guard !isLit || flow.classForm != .emoji(emoji) else { return }
        ignite(emoji, slots: slots)
    }

    /// Makes the period free, or a class again when it already was.
    private func free(_ slot: ClassSlot, slots: [ClassSlot]) {
        focus = nil
        guard !model.config.freePeriods.contains(slot.period) else {
            model.updateConfig { $0.freePeriods.remove(slot.period) }
            show(slot)
            return
        }
        moveOnSoon()
        // The class it had is kept, for when it is one again.
        save()
        model.updateConfig { $0.freePeriods.insert(slot.period) }
        name = ""
        room = ""
        ignite(ScheduleStyle.emoji(for: .free, name: nil), slots: slots)
    }

    private func ignite(_ emoji: String, slots: [ClassSlot]) {
        isLit = true
        form(.emoji(emoji))
        flow.feel.ignite(note: slots.firstIndex { $0.period == period } ?? 0)
        flow.stage.ignite()
    }

    private func form(_ form: LightForm) {
        flow.classForm = form
        flow.stage.show(form, over: 1)
    }

    /// The keyboard has gone: whatever was typed is the answer, even nothing.
    private func finishTyping(_ slots: [ClassSlot]) {
        save()
        guard !flow.isLeaving else { return }
        if name.nilIfBlank != nil {
            light(slots)
        } else if let period, !model.config.freePeriods.contains(period), isLit {
            isLit = false
            form(.world)
        }
    }

    private func save() {
        guard let period else { return }
        // A free period keeps the class it had, for when it is one again.
        guard name.nilIfBlank != nil || !model.config.freePeriods.contains(period) else { return }
        let key = PeriodID.period(period).storageKey
        var details = model.config.customizations[key] ?? PeriodCustomization()
        details.name = name.nilIfBlank
        details.room = room.nilIfBlank
        let isNamed = details.name != nil && model.config.freePeriods.contains(period)
        guard isNamed || details != (model.config.customizations[key] ?? PeriodCustomization()) else { return }
        model.updateConfig { config in
            // A free period that gets a name is a class again.
            if isNamed { config.freePeriods.remove(period) }
            config.customizations[key] = details.isEmpty ? nil : details
        }
    }
}

/// A period the student has a class in, or could: any that lunch leaves alone.
private struct ClassSlot: Identifiable {
    let period: Int
    let start: Date
    let end: Date

    var id: Int { period }

    static func all(in config: UserConfig, catalog: BellScheduleCatalog) -> [ClassSlot] {
        let day = standardTemplate(config: config, catalog: catalog)
        return UserConfig.periodRange.compactMap { period in
            day.first {
                $0.role == .classPeriod && $0.customizationID == .period(period)
                    || $0.role == .free && $0.periodID == .period(period) && config.freePeriods.contains(period)
            }
            .map { ClassSlot(period: period, start: $0.start, end: $0.end) }
        }
    }

    /// What the class is called, or nil when it has no name or the period is free.
    func name(in config: UserConfig) -> String? {
        guard !config.freePeriods.contains(period) else { return nil }
        return config.customization(for: .period(period))?.name?.nilIfBlank
    }

    func isLit(in config: UserConfig) -> Bool {
        name(in: config) != nil || config.freePeriods.contains(period)
    }

    func emoji(in config: UserConfig) -> String {
        guard !config.freePeriods.contains(period) else { return ScheduleStyle.emoji(for: .free, name: nil) }
        return config.customization(for: .period(period))?.emoji?.nilIfBlank
            ?? ScheduleStyle.subjectEmoji(name(in: config))
    }
}

/// Class names to offer. The most common come first, and any class can still
/// be typed.
private enum Subject {
    private static let common = [
        "English", "Algebra", "Biology", "Geometry", "Chemistry", "World History", "Physics", "US History",
        "PE", "Spanish", "Precalculus", "Government", "Calculus", "Computer Science", "Statistics", "Psychology",
        "Health", "French", "Economics", "Art", "Band", "Orchestra", "Choir", "Photography", "Engineering",
        "Business", "Mandarin", "German", "Hebrew", "Latin", "Theatre", "Dance", "Astronomy", "Anatomy",
        "Environmental Science", "Accounting", "Marketing", "Journalism", "Film", "Ceramics", "Culinary Arts",
        "Driver Education", "Sociology", "Creative Writing",
    ]
    private static let advanced = [
        "AP Biology", "AP Calculus", "AP Chemistry", "AP Computer Science", "AP Economics", "AP English",
        "AP Environmental Science", "AP Government", "AP Human Geography", "AP Physics", "AP Psychology",
        "AP Spanish", "AP Statistics", "AP US History", "AP World History",
    ]

    /// The common subjects, or those with a word that starts with each word typed.
    static func matching(_ typed: String) -> [String] {
        let words = typed.lowercased().split(separator: " ")
        return words.isEmpty ? common : (common + advanced).filter { subject in
            let parts = subject.lowercased().split(separator: " ")
            return words.allSatisfy { word in parts.contains { $0.hasPrefix(word) } }
        }
    }
}
