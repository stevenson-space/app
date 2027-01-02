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
    @Environment(\.verticalSizeClass) private var verticalSizeClass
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
    /// How tall a match is, at the least.
    @ScaledMetric(relativeTo: .body) private var matchHeight = 44.0

    var body: some View {
        let slots = ClassSlot.all(in: model.config, catalog: model.catalog, freedHalves: flow.freedHalves)
        let current = slots.first { $0.period == period } ?? slots.first

        let isSearching = isSearching

        // The keyboard and the matches leave little room, so the light gives way.
        OnboardingPage(height: 0.56, minStage: focus == nil ? 150 : 64, holdsActions: focus == nil,
                       hasActions: !isSearching, stageTouch: { point, _ in if point != nil { focus = nil } }) { _ in
            OnTheLight {
                if let current, !isLit {
                    Text(String(current.period))
                        .font(.system(size: OnTheLight<EmptyView>.unit * 0.15, weight: .semibold, design: .rounded))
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
                        // What comes and goes in it moves with it.
                        .geometryGroup()
                    // One goes as the other comes, in the same place.
                    ZStack(alignment: .top) {
                        if isSearching {
                            matches(slots)
                                .allowsHitTesting(isReady)
                                .transition(.asymmetric(
                                    insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.06))
                                        .combined(with: reduceMotion ? .identity : .scale(scale: 0.96, anchor: .top)),
                                    removal: .fadesOut(over: 0.15, unless: reduceMotion)))
                        } else {
                            options(current, slots: slots)
                                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.12)),
                                                        removal: .fadesOut(over: 0.12, unless: reduceMotion)))
                        }
                    }
                    // As wide for either, or the matches would come in from one side.
                    .frame(maxWidth: .infinity)
                    .geometryGroup()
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
                // At once when it has only made room for the matches.
                .arrives(after: isReady ? 0.05 : 0.5)
            }
        }
        // The gaps between things can be swiped too.
        .contentShape(.rect)
        .gesture(SwipeDown(isEnabled: focus != nil) { focus = nil })
        // Where the words scroll, a swipe scrolls them, and takes the keyboard once it reaches it.
        .scrollDismissesKeyboard(.interactively)
        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: isSearching)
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

    /// What else there is to say about the period: that it is free, or the room
    /// and how long the class runs.
    private func options(_ slot: ClassSlot, slots: [ClassSlot]) -> some View {
        // Half a class, left over by an older lunch, can't run longer.
        let hasLength = !isFree(slot) && slot.half == nil
        // All three are too wide for the smallest phone in larger text, or on its side.
        let isStacked = dynamicTypeSize >= .xxLarge || verticalSizeClass == .compact
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(spacing: 8) {
            layout {
                Button { free(slot, slots: slots) } label: {
                    Text("Free period")
                        .fontWeight(.medium)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                }
                .buttonStyle(OnboardingChoiceStyle(isSelected: isFree(slot)))
                // A long room is what gives way.
                .layoutPriority(1)
                .accessibilityAddTraits(isFree(slot) ? .isSelected : [])
                .allowsHitTesting(isReady)
                if !isFree(slot) {
                    // A vertical field has no width of its own, so it takes that of its text.
                    // Once it is typed, the text stands in for the field, which
                    // would show only the end of a long one.
                    Text(room.isEmpty ? "+ Room" : room)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        .opacity(showsRoomText ? 1 : 0)
                        .accessibilityHidden(true)
                        .overlay {
                            // Reads as a button until it is tapped, and as a placeholder from then on.
                            TextField("", text: $room, prompt: Text("+ Room").foregroundStyle(.white.opacity(focus == .room ? 0.5 : 1)),
                                      axis: .vertical)
                                .fontWeight(.medium)
                                .lineLimit(1)
                                .foregroundStyle(showsRoomText ? .clear : .white)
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
                if hasLength, !isStacked { lengthMenu(slot) }
            }
            // Out of the way of the keyboard, as the day so far is.
            if hasLength, isStacked, focus == nil { lengthMenu(slot) }
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
    }

    /// How long the class runs: its period, or half of one next door as well.
    private func lengthMenu(_ slot: ClassSlot) -> some View {
        let config = model.config
        let length = config.classLength(anchor: slot.period)
        return Menu {
            ForEach(config.classLengths(anchor: slot.period), id: \.self) { choice in
                Toggle(isOn: Binding(get: { choice == length }, set: { _ in setLength(choice, of: slot) })) {
                    Text(title(of: choice, at: slot.period))
                    if let effect = effect(of: choice, on: slot) { Text(effect) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(title(of: length, at: slot.period))
                    .fontWeight(.medium)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.68))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            // A menu keeps the width it had when its title changes, and cuts it short.
            .fixedSize()
        }
        .menuOrder(.fixed)
        .buttonStyle(OnboardingChoiceStyle())
        .accessibilityLabel("\(PeriodID.ordinal(slot.period)) period length")
        .accessibilityValue(title(of: length, at: slot.period))
        .allowsHitTesting(isReady)
    }

    private func title(of length: ClassLength, at period: Int) -> String {
        switch length {
        case .standard: "1 period"
        case .extendsForward: "\(period)A–\(period + 1)A"
        case .startsEarly: "\(period - 1)B–\(period)B"
        }
    }

    /// When the class would meet, and where lunch goes if it has to move over.
    private func effect(of length: ClassLength, on slot: ClassSlot) -> String? {
        var config = model.config
        config.setClassLength(anchor: slot.period, length)
        guard let meeting = ClassSlot.all(in: config, catalog: model.catalog).first(where: { $0.period == slot.period })
        else { return nil }
        let times = TimeDisplay.range(meeting.start, meeting.end, config.timeFormat)
        guard let lunch = config.lunch, lunch != model.config.lunch else { return times }
        return times + " · lunch in \(lunch.basePeriod)" + (lunch.choice == .full ? "" : lunch.choice.rawValue)
    }

    private func setLength(_ length: ClassLength, of slot: ClassSlot) {
        guard length != model.config.classLength(anchor: slot.period) else { return }
        // What has been typed goes with it.
        save()
        keepWhole(slot.period)
        flow.feel.tick()
        model.updateConfig { $0.setClassLength(anchor: slot.period, length) }
    }

    private var showsRoomText: Bool { focus != .room && !room.isEmpty }

    private func isFree(_ slot: ClassSlot) -> Bool { slot.isFree(in: model.config) }

    // MARK: - Suggestions

    /// Whether a name is being typed that hasn't been settled on. One that ends
    /// in Return is on its way to being so.
    private var isSearching: Bool {
        focus == .name && name.nilIfBlank != nil && name != settled && !name.contains(where: \.isNewline)
    }

    /// The school's courses that match, and what was typed as it is, since any
    /// name will do. The room for them stays the same as they come and go, so
    /// that nothing round them moves. Where they don't all fit, the best stay.
    @ViewBuilder
    private func matches(_ slots: [ClassSlot]) -> some View {
        let courses = CourseCatalog.suggestions(for: name)
        if dynamicTypeSize.isAccessibilitySize {
            // The page scrolls, and a name can take several lines.
            matchList(courses, height: nil, slots: slots)
        } else {
            let rows = WholeRows(least: matchHeight, roomy: matchHeight * 1.15, limit: 5)
            rows {
                GeometryReader { geometry in
                    let (count, height) = rows.fit(in: geometry.size.height)
                    matchList(Array(courses.prefix(count - (typedMatch == nil ? 0 : 1))), height: height, slots: slots)
                }
            }
        }
    }

    /// What was typed, unless it is a course already, however it is typed.
    private var typedMatch: String? {
        CourseCatalog.course(named: name) == nil ? name.nilIfBlank : nil
    }

    private func matchList(_ courses: [String], height: CGFloat?, slots: [ClassSlot]) -> some View {
        let typed = typedMatch
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(spacing: 0) {
            ForEach(courses, id: \.self) { course in
                match(course, isLast: typed == nil && course == courses.last, height: height, slots: slots) {
                    Text(ScheduleStyle.subjectEmoji(course)).font(.callout)
                } title: {
                    Text(highlighted(course))
                }
            }
            if let typed {
                match(typed, isLast: true, height: height, slots: slots) {
                    Image(systemName: "plus").font(.footnote.weight(.semibold))
                } title: {
                    Text("Use “\(typed)”")
                }
            }
        }
        .background(.white.opacity(0.09), in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(contrast == .increased ? 0.7 : 0.10)) }
        .padding(.horizontal, 24)
        // Those that stay move to their new places as the others come and go.
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: courses)
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: typed == nil)
    }

    private func match(_ answer: String, isLast: Bool, height: CGFloat?, slots: [ClassSlot],
                       @ViewBuilder icon: () -> some View, @ViewBuilder title: () -> some View) -> some View {
        Button {
            name = answer
            settle(slots)
            save()
        } label: {
            HStack(spacing: 12) {
                icon()
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.10), in: .circle)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .accessibilityHidden(true)
                title()
                    .contentTransition(.identity)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .font(.body)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, height == nil ? 6 : 0)
            .frame(height: height)
            .frame(minHeight: 44)
            .overlay(alignment: .bottom) {
                Rectangle().fill(.white.opacity(0.10)).frame(height: 0.5).padding(.leading, 54)
                    .opacity(isLast ? 0 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(MatchStyle())
        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.08)),
                                removal: .fadesOut(over: 0.12, unless: reduceMotion)))
    }

    /// The course with what was typed picked out in it. One found by a nickname
    /// has nothing to pick out, and is left as it is.
    private func highlighted(_ course: String) -> AttributedString {
        let whole = AttributedString(course)
        guard contrast != .increased else { return whole }
        var title = whole
        title.foregroundColor = .white.opacity(0.68)
        var isFound = false
        for word in name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            var rest = title.startIndex..<title.endIndex
            while let range = title[rest].range(of: String(word), options: [.caseInsensitive, .diacriticInsensitive]) {
                let isStart = range.lowerBound == title.startIndex
                    || !title.characters[title.characters.index(before: range.lowerBound)].isLetter
                if isStart {
                    title[range].foregroundColor = .white
                    isFound = true
                    break
                }
                rest = range.upperBound..<title.endIndex
            }
        }
        return isFound ? title : whole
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
                        .accessibilityLabel("\(PeriodID.ordinal(number)) period, " + (isLunch ? "lunch" : "part of a longer class"))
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
        if isFree(slot) {
            model.updateConfig { restoreClass(slot.period, in: &$0) }
            forgetFreed(slot.period)
            show(slot)
            return
        }
        // The class it had is kept, for when it is one again.
        save()
        let own = HalfSlotAssignment.classSlot(anchor: slot.period)
        let plan = model.config.plan(for: slot.period)
        // A legacy half-period lunch leaves only the other half as a class;
        // freeing that class must leave the lunch half untouched.
        let ownHalf: Half? = switch (plan.a == own, plan.b == own) {
        case (true, false): .a
        case (false, true): .b
        default: nil
        }
        flow.freedLengths[slot.period] = model.config.classLength(anchor: slot.period)
        model.updateConfig { config in
            if let ownHalf {
                config.retractClassClaims(anchor: slot.period)
                config.setSlot(period: slot.period, half: ownHalf, to: .free)
            } else {
                config.freePeriods.insert(slot.period)
            }
        }
        if let ownHalf, !model.config.freePeriods.contains(slot.period) {
            flow.freedHalves[slot.period] = ownHalf
        }
        name = ""
        room = ""
        settled = nil
        ignite(ScheduleStyle.emoji(for: .free, name: nil), slots: slots)
    }

    /// Makes a free period the class it was, as long as it was unless something
    /// else has the half it ran into.
    private func restoreClass(_ period: Int, in config: inout UserConfig) {
        let own = HalfSlotAssignment.classSlot(anchor: period)
        if let freedHalf = flow.freedHalves[period] {
            config.setSlot(period: period, half: freedHalf, to: own)
        } else {
            config.freePeriods.remove(period)
        }
        guard let length = flow.freedLengths[period], length != .standard else { return }
        let neighbor = length == .extendsForward ? period + 1 : period - 1
        let plan = config.plan(for: neighbor)
        if plan.isStandardClass(for: neighbor) || plan.slot(length == .extendsForward ? .a : .b) == .free {
            config.setClassLength(anchor: period, length)
        }
    }

    /// The period has an answer of its own, so a freed class that ran into it
    /// doesn't take half of it back.
    private func keepWhole(_ period: Int) {
        if flow.freedLengths[period - 1] == .extendsForward { flow.freedLengths[period - 1] = .standard }
        if flow.freedLengths[period + 1] == .startsEarly { flow.freedLengths[period + 1] = .standard }
    }

    private func forgetFreed(_ period: Int) {
        flow.freedHalves[period] = nil
        flow.freedLengths[period] = nil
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

    /// Only apply catalog spelling to new input. Guided Setup also saves
    /// when leaving a period or editing just its room.
    private var typedName: String? {
        guard let typed = name.nilIfBlank else { return nil }
        if let period, let saved = model.config.customization(for: .period(period))?.name,
           typed == saved.nilIfBlank { return saved }
        return CourseCatalog.course(named: typed) ?? typed
    }

    private func save() {
        guard let period else { return }
        let freedHalf = flow.freedHalves[period]
        let isCurrentlyFree = freedHalf.map { model.config.plan(for: period).slot($0) == .free }
            ?? model.config.freePeriods.contains(period)
        let typedName = typedName
        // A free period keeps the class it had, for when it is one again.
        guard typedName != nil || !isCurrentlyFree else { return }
        let key = PeriodID.period(period).storageKey
        var details = model.config.customizations[key] ?? PeriodCustomization()
        let isNewName = typedName != nil && typedName != details.name
        details.name = typedName
        details.room = room.nilIfBlank
        let isNamed = details.name != nil && isCurrentlyFree
        guard isNamed || details != (model.config.customizations[key] ?? PeriodCustomization()) else { return }
        model.updateConfig { config in
            // A free period that gets a name is a class again.
            if isNamed { restoreClass(period, in: &config) }
            config.customizations[key] = details.isEmpty ? nil : details
        }
        if isNamed { forgetFreed(period) }
        if isNewName { keepWhole(period) }
    }
}

/// A swipe down to put the keyboard away, as a scroll view has. The page has to
/// fit what the keyboard leaves of the screen, so it can't be one. It takes the
/// touch from the match or button it starts on, and leaves other drags alone.
private struct SwipeDown: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let action: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        pan.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        if pan.state == .began { action() }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return velocity.y > abs(velocity.x)
        }
    }
}

/// Keeps what it holds at the centre of the light and in proportion to it. The
/// light takes longer than the page does to make room for the keyboard.
private struct OnTheLight<Content: View>: View {
    /// What one stage unit is worth to the content: the most it ever is, so that
    /// it is only ever drawn smaller.
    static var unit: CGFloat { 560 }

    @Environment(OnboardingFlow.self) private var flow

    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(paused: !flow.stage.placementMotion.isMoving)) { _ in
                let stage = geometry.frame(in: .global)
                let light = flow.stage.point(0, 0)
                ZStack { content }
                    .scaleEffect((flow.stage.point(1, 0).x - light.x) / Self.unit)
                    .position(x: light.x - stage.minX, y: light.y - stage.minY)
            }
        }
    }
}

/// As tall as the whole rows there is room for, up to a limit. They are roomy if
/// that many fit.
private struct WholeRows: Layout {
    let least: CGFloat
    let roomy: CGFloat
    let limit: Int

    func fit(in height: CGFloat) -> (count: Int, height: CGFloat) {
        // Half a point for what rounding to pixels takes off.
        if height + 0.5 >= roomy * CGFloat(limit) { return (limit, roomy) }
        return (min(max(Int((height + 0.5) / least), 1), limit), least)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (count, height) = fit(in: min(proposal.height ?? .infinity, roomy * CGFloat(limit)))
        return CGSize(width: proposal.replacingUnspecifiedDimensions().width, height: CGFloat(count) * height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

/// A match, lit while it is pressed.
private struct MatchStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.white.opacity(configuration.isPressed ? 0.12 : 0))
            // iOS 18 keeps the matches up until this ends, over what has jumped
            // into their place with Reduce Motion.
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// A period the student has a class in, or could: any that lunch leaves alone.
private struct ClassSlot: Identifiable {
    let period: Int
    let half: Half?
    let start: Date
    let end: Date

    var id: Int { period }

    static func all(in config: UserConfig, catalog: BellScheduleCatalog,
                    freedHalves: [Int: Half] = [:]) -> [ClassSlot] {
        let day = standardTemplate(config: config, catalog: catalog)
        return UserConfig.periodRange.compactMap { period in
            let freedHalf = freedHalves[period]
            return day.first {
                $0.role == .classPeriod && $0.customizationID == .period(period)
                    || $0.role == .free && $0.periodID == .period(period)
                        && (config.freePeriods.contains(period) || ($0.half != nil && $0.half == freedHalf))
            }
            .map { ClassSlot(period: period, half: $0.half, start: $0.start, end: $0.end) }
        }
    }

    func isFree(in config: UserConfig) -> Bool {
        if let half {
            return config.plan(for: period).slot(half) == .free
        }
        return config.freePeriods.contains(period)
    }

    /// What the class is called, or nil when it has no name or the period is free.
    func name(in config: UserConfig) -> String? {
        guard !isFree(in: config) else { return nil }
        return config.customization(for: .period(period))?.name?.nilIfBlank
    }

    func isLit(in config: UserConfig) -> Bool {
        name(in: config) != nil || isFree(in: config)
    }

    func emoji(in config: UserConfig) -> String {
        guard !isFree(in: config) else { return ScheduleStyle.emoji(for: .free, name: nil) }
        return config.customization(for: .period(period))?.emoji?.nilIfBlank
            ?? ScheduleStyle.subjectEmoji(name(in: config))
    }
}
