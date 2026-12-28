import ScheduleKit
import SwiftUI

/// The student's classes, one at a time. Each starts as a blank world with its
/// period's number. Its name is typed, with the school's own courses offered to
/// match, and then the world collapses and forms again as the class's emoji, on
/// the next note up.
struct ClassesScene: View {
    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field { case name, room }

    @State private var period: Int?
    // Typed text is held here and saved when it is finished with, not on every
    // keystroke: each save reloads the widgets.
    @State private var name = ""
    @State private var room = ""
    /// The name the student has settled on, by choosing it or by finishing typing.
    @State private var settled: String?
    /// Whether the class on show has caught light.
    @State private var isLit = false
    /// Whether the class has been up long enough for a tap to be meant for it.
    @State private var isReady = false
    @FocusState private var focus: Field?
    @AccessibilityFocusState private var isPeriodFocused: Bool

    var body: some View {
        let slots = ClassSlot.all(in: model.config, catalog: model.catalog)
        let current = slots.first { $0.period == period } ?? slots.first

        let isSearching = isSearching

        // The keyboard and the matches leave little room, so the light gives way.
        OnboardingPage(height: 0.56, minStage: focus == nil ? 150 : 64, turnsPages: false, holdsActions: focus == nil,
                       hasActions: !isSearching, stageTouch: { point, _ in if point != nil { focus = nil } }) { metrics in
            OnTheLight {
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
                VStack(spacing: isSearching ? 10 : 14) {
                    question(current)
                    nameField(current, slots: slots)
                    if isSearching {
                        matches(slots)
                            .allowsHitTesting(isReady)
                    } else {
                        options(current, slots: slots)
                    }
                    if focus == nil {
                        periods(slots, current: current)
                    }
                }
                .arrives(after: 0.35)
            }
        } actions: {
            if let current {
                let next = next(after: current, in: slots)
                Group {
                    Button(isLit ? (next == nil ? "Continue" : "Next period") : "Skip this period") {
                        advance(to: next, slots: slots)
                    }
                    .buttonStyle(OnboardingPrimaryButtonStyle(isQuiet: !isLit))
                    .contentTransition(.opacity)
                    .allowsHitTesting(isReady)
                    if next != nil, focus == nil {
                        Button("Finish later") { advance(to: nil, slots: slots) }
                            .buttonStyle(OnboardingQuietButtonStyle())
                    }
                }
                .arrives(after: 0.5)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: focus == nil)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: isLit)
        .onAppear {
            guard period == nil else { return }
            // Pick up at the first class without a name.
            show(slots.first { !$0.isLit(in: model.config) } ?? slots.first)
            isPeriodFocused = true
        }
        // The keyboard has no place over the last bell, or over Home.
        .onChange(of: flow.isLeaving) { focus = nil }
        .onChange(of: focus) { old, new in
            if new == nil, old != nil { finishTyping(slots) }
        }
        .onChange(of: name) {
            // Cleared, so there is a class to name again.
            guard name.nilIfBlank == nil, isLit, let current, !isFree(current) else { return }
            settled = nil
            isLit = false
            form(.world)
            save()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { save() }
        }
        .onDisappear(perform: save)
        .task(id: period) {
            // A tap that lands as the class changes was meant for the one before.
            isReady = false
            try? await Task.sleep(for: .seconds(0.45))
            if !Task.isCancelled { isReady = true }
        }
    }

    // MARK: - The class on show

    private func question(_ slot: ClassSlot) -> some View {
        VStack(spacing: 4) {
            if focus == nil {
                Text("What’s \(PeriodID.ordinal(slot.period)) period?")
                    .font(.title.weight(.light))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isPeriodFocused)
            }
            Text("\(PeriodID.ordinal(slot.period)) period · \(TimeDisplay.range(slot.start, slot.end, model.config.timeFormat))")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.68))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
    }

    private func nameField(_ slot: ClassSlot, slots: [ClassSlot]) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.white.opacity(0.68))
                .accessibilityHidden(true)
            // A vertical field, so that Return keeps the keyboard up for the next
            // name. From a hardware keyboard it is submitted instead.
            TextField("", text: $name, prompt: Text(isFree(slot) ? "Free period" : "Enter a class name").foregroundStyle(.white.opacity(0.68)),
                      axis: .vertical)
                .lineLimit(1...2)
                .foregroundStyle(.white)
                .textInputAutocapitalization(.words)
                // It would turn "apush" into something else.
                .autocorrectionDisabled()
                .submitLabel(.next)
                .onSubmit { advance(to: next(after: slot, in: slots), slots: slots) }
                .onReturn(in: $name) { advance(to: next(after: slot, in: slots), slots: slots) }
                .focused($focus, equals: .name)
                .accessibilityLabel("\(PeriodID.ordinal(slot.period)) period class name")
                .padding(.vertical, 6)
                .frame(minHeight: 50)
            if !name.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { name = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.68))
                    .frame(minWidth: 44, minHeight: 50)
                    .contentShape(.rect)
                    .padding(.trailing, -14)
            }
        }
        .font(.body)
        .tint(.white)
        .padding(.horizontal, 16)
        .background(.white.opacity(0.13), in: .rect(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(focus == .name || contrast == .increased ? 0.7 : 0.25))
        }
        .contentShape(.rect)
        .onTapGesture { focus = .name }
        .padding(.horizontal, 24)
    }

    /// What else there is to say about the period: that it is free, or the room.
    private func options(_ slot: ClassSlot, slots: [ClassSlot]) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button { free(slot, slots: slots) } label: {
                Text("Free period")
                    .fontWeight(.medium)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
            }
            .buttonStyle(OnboardingChoiceStyle(isSelected: isFree(slot)))
            .accessibilityAddTraits(isFree(slot) ? .isSelected : [])
            .allowsHitTesting(isReady)
            if !isFree(slot) {
                // A vertical field has no width of its own, so it takes that of its text.
                Text(room.isEmpty ? "+ Room" : room)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .hidden()
                    .overlay {
                        // Reads as a button until it is tapped, and as a placeholder from then on.
                        TextField("", text: $room, prompt: Text("+ Room").foregroundStyle(.white.opacity(focus == .room ? 0.5 : 1)),
                                  axis: .vertical)
                            .fontWeight(.medium)
                            .lineLimit(1)
                            .foregroundStyle(.white)
                            .tint(.white)
                            .multilineTextAlignment(.center)
                            .submitLabel(.next)
                            .onSubmit { advance(to: next(after: slot, in: slots), slots: slots) }
                            .onReturn(in: $room) { advance(to: next(after: slot, in: slots), slots: slots) }
                            .focused($focus, equals: .room)
                            .accessibilityLabel("\(PeriodID.ordinal(slot.period)) period room")
                            // Room for the cursor.
                            .padding(.horizontal, -12)
                    }
                    .padding(.horizontal, 16)
                    .frame(minWidth: 88, minHeight: 44)
                    .background(.white.opacity(0.13), in: .rect(cornerRadius: 18, style: .continuous))
                    .overlay {
                        if contrast == .increased {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.7))
                        }
                    }
                    .contentShape(.rect)
                    .onTapGesture { focus = .room }
            }
        }
        .font(.subheadline)
    }

    private func isFree(_ slot: ClassSlot) -> Bool { model.config.freePeriods.contains(slot.period) }

    // MARK: - Suggestions

    /// Whether a name is being typed that hasn't been settled on. One that ends
    /// in Return is on its way to being so.
    private var isSearching: Bool {
        focus == .name && name.nilIfBlank != nil && name != settled && !name.contains(where: \.isNewline)
    }

    /// The school's courses that match, and what was typed as it is, since any
    /// name will do. Where there is no room for them all, the best stay.
    private func matches(_ slots: [ClassSlot]) -> some View {
        let courses = CourseCatalog.suggestions(for: name)
        return ViewThatFits(in: .vertical) {
            ForEach((0...courses.count).reversed(), id: \.self) { count in
                matchList(Array(courses.prefix(count)), slots: slots)
            }
        }
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 24)
    }

    private func matchList(_ courses: [String], slots: [ClassSlot]) -> some View {
        // Nothing to add when it is a course already, however it is typed.
        let typed = CourseCatalog.course(named: name) == nil ? name.nilIfBlank : nil
        return VStack(spacing: 0) {
            ForEach(courses, id: \.self) { course in
                match(course, slots: slots) {
                    Text(ScheduleStyle.subjectEmoji(course)).accessibilityHidden(true)
                } title: {
                    Text(course)
                }
                if typed != nil || course != courses.last {
                    Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5).padding(.leading, 52)
                }
            }
            if let typed {
                match(typed, slots: slots) {
                    Image(systemName: "plus").accessibilityHidden(true)
                } title: {
                    Text("Use “\(typed)”")
                }
            }
        }
    }

    private func match(_ answer: String, slots: [ClassSlot], @ViewBuilder icon: () -> some View,
                       @ViewBuilder title: () -> some View) -> some View {
        Button {
            name = answer
            settle(slots)
            save()
        } label: {
            HStack(spacing: 12) {
                icon().frame(minWidth: 26)
                title()
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .font(.body)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - The day so far

    /// Every period of the day, lit as it gets a name. Tapping one goes to it.
    private func periods(_ slots: [ClassSlot], current: ClassSlot) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(UserConfig.periodRange), id: \.self) { number in
                if let slot = slots.first(where: { $0.period == number }) {
                    let isLit = slot.isLit(in: model.config)
                    Button {
                        save()
                        flow.feel.tick()
                        show(slot)
                    } label: {
                        self.number(number, fill: isLit ? Color(red: 0.50, green: 0.86, blue: 0.80) : .white.opacity(0.13),
                                    ink: isLit ? StevensonPalette.cardInk : .white, isCurrent: slot.period == current.period)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(PeriodID.ordinal(number)) period")
                    .accessibilityValue(slot.name(in: model.config) ?? (isLit ? "Free" : "No class yet"))
                    .accessibilityAddTraits(slot.period == current.period ? .isSelected : [])
                } else {
                    // Lunch, or a period a longer class beside it has taken up.
                    let isLunch = number == model.config.lunch?.basePeriod
                    self.number(number, fill: .clear,
                                ink: isLunch ? Color(red: 0.94, green: 0.72, blue: 0.29) : .white.opacity(0.5), isCurrent: false)
                        .accessibilityElement()
                        .accessibilityLabel("\(PeriodID.ordinal(number)) period" + (isLunch ? ", lunch" : ""))
                }
            }
        }
        // Eight of them share one row, whatever the text size.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityShowsLargeContentViewer()
        .frame(maxWidth: 376)
        .padding(.horizontal, 8)
    }

    private func number(_ number: Int, fill: Color, ink: Color, isCurrent: Bool) -> some View {
        Text(String(number))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ink)
            .frame(width: 32, height: 32)
            .background(fill, in: .circle)
            .overlay {
                Circle().stroke(.white, lineWidth: 1.5).padding(-3).opacity(isCurrent ? 1 : 0)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
    }

    // MARK: - Moving and saving

    /// The next class still without a name.
    private func next(after slot: ClassSlot, in slots: [ClassSlot]) -> ClassSlot? {
        slots.first { $0.period > slot.period && !$0.isLit(in: model.config) }
    }

    /// Whatever has been typed is the answer. The keyboard stays up for the next
    /// name if it was up for this one.
    private func advance(to next: ClassSlot?, slots: [ClassSlot]) {
        save()
        if let next {
            if isSearching, let index = slots.firstIndex(where: { $0.period == period }) {
                // Named and left at once, so its note is all there is time for.
                flow.feel.arrive(note: index)
            } else {
                flow.feel.tick()
            }
            show(next)
            if focus != nil { focus = .name } else { isPeriodFocused = true }
        } else {
            flow.goOn()
        }
    }

    private func show(_ slot: ClassSlot?) {
        guard let slot else { return }
        period = slot.period
        name = slot.name(in: model.config) ?? ""
        settled = name.nilIfBlank
        room = model.config.customization(for: .period(slot.period))?.room ?? ""
        isLit = slot.isLit(in: model.config)
        form(isLit ? .emoji(slot.emoji(in: model.config)) : .world)
    }

    /// Takes the name as the answer, and forms the class out of the light if it
    /// isn't already.
    private func settle(_ slots: [ClassSlot]) {
        guard let period, let typed = name.nilIfBlank else { return }
        settled = name
        let emoji = model.config.customization(for: .period(period))?.emoji?.nilIfBlank ?? ScheduleStyle.subjectEmoji(typed)
        guard !isLit || flow.classForm != .emoji(emoji) else { return }
        ignite(emoji, slots: slots)
    }

    /// Makes the period free, or a class again when it already was.
    private func free(_ slot: ClassSlot, slots: [ClassSlot]) {
        guard !model.config.freePeriods.contains(slot.period) else {
            model.updateConfig { $0.freePeriods.remove(slot.period) }
            show(slot)
            return
        }
        // The class it had is kept, for when it is one again.
        save()
        model.updateConfig { $0.freePeriods.insert(slot.period) }
        name = ""
        room = ""
        settled = nil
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

    /// The keyboard has gone: whatever was typed is the answer.
    private func finishTyping(_ slots: [ClassSlot]) {
        name = typedName ?? ""
        save()
        if !flow.isLeaving { settle(slots) }
    }

    /// What was typed, spelled as the school does if it is one of its courses.
    private var typedName: String? {
        name.nilIfBlank.map { CourseCatalog.course(named: $0) ?? $0 }
    }

    private func save() {
        guard let period else { return }
        // A free period keeps the class it had, for when it is one again.
        guard typedName != nil || !model.config.freePeriods.contains(period) else { return }
        let key = PeriodID.period(period).storageKey
        var details = model.config.customizations[key] ?? PeriodCustomization()
        details.name = typedName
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

/// Keeps what it holds at the centre of the light, which takes longer than the
/// page does to make room for the keyboard.
private struct OnTheLight<Content: View>: View {
    @Environment(OnboardingFlow.self) private var flow

    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation) { _ in
                let stage = geometry.frame(in: .global)
                let light = flow.stage.point(0, 0)
                ZStack { content }
                    .position(x: light.x - stage.minX, y: light.y - stage.minY)
            }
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
