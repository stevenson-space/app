import ScheduleKit
import SwiftUI

/// A school day as curtains of light, one per period, from the real bell
/// tables. A finger across it reads off each period. Until it is touched it
/// shows that by itself once, then runs through the schedules.
struct DayScene: View {
    private static let families: [BellFamily] = [.standard, .lateArrival, .pmAssembly, .activityPeriod]
    private static let height: CGFloat = 0.82

    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var family = BellFamily.standard
    @State private var picked: Int?
    @State private var isTouched = false
    /// A fingertip for the touch the scene makes by itself.
    @State private var showsFingertip = false
    @State private var fingertipX = Self.reach.lowerBound

    /// How far across the stage a day runs.
    private static let reach = -0.43...0.43
    private static let fingerHeight = -0.06

    private var blocks: [Block] { model.catalog.schedule(family: family)?.fullBlocks ?? [] }
    /// The block picked out, which a schedule with fewer of them may not have.
    private var pickedBlock: Block? { picked.flatMap { blocks.indices.contains($0) ? blocks[$0] : nil } }

    var body: some View {
        OnboardingPage(height: Self.height, stageTouch: touch) { metrics in
            ZStack {
                reading
                    .position(metrics.point(0, 0.33))
                // The same periods from one schedule to the next, so they move with the light.
                ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                    let isPicked = picked == index
                    mark(for: block)
                        .font(.system(size: max(metrics.unit * 0.038, 11), weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(picked == nil || isPicked ? 0.95 : 0.4))
                        // Clear of the glow under the finger.
                        .scaleEffect(isPicked && !reduceMotion ? 1.7 : 1)
                        .offset(y: isPicked && !reduceMotion ? metrics.unit * 0.045 : 0)
                        .position(metrics.point(CGFloat(middle(of: block)), -0.255))
                        .transition(.opacity)
                }
                .animation(.snappy(duration: 0.2), value: picked)
                Circle()
                    .fill(.white.opacity(0.20))
                    .strokeBorder(.white.opacity(0.55), lineWidth: 1.5)
                    .frame(width: metrics.unit * 0.11, height: metrics.unit * 0.11)
                    .scaleEffect(showsFingertip || reduceMotion ? 1 : 1.5)
                    .opacity(showsFingertip ? 1 : 0)
                    .position(metrics.point(fingertipX, Self.fingerHeight))
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.8), value: family)
            .fadesInPlace(on: family)
            .arrives(after: 0.55)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name(of: family)) bell schedule")
            .accessibilityValue(pickedBlock.map { "\(title(of: $0)), \(times(of: $0))" } ?? summary)
            .accessibilityAdjustableAction { direction in
                let next = picked.map { direction == .increment ? $0 + 1 : $0 - 1 } ?? 0
                pick(min(max(next, 0), blocks.count - 1))
            }
        } words: {
            VStack(spacing: 18) {
                families
                    .arrives(after: 0.65)
                OnboardingWords(headline: "The right bells,\nevery day.",
                                detail: "Late Arrival, assemblies, days off.\nThe app already knows.")
            }
        } actions: {
            Button("Continue") { flow.go(to: .studentID) }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .arrives(after: 0.5)
        }
        .onChange(of: family, initial: true) {
            picked = nil
            flow.stage.pick(segment: nil)
            flow.stage.show(lightDay)
        }
        .onDisappear { flow.stage.pick(segment: nil) }
        .task(id: isTouched) {
            guard !isTouched, !voiceOver else { return }
            try? await Task.sleep(for: .seconds(1.3))
            await sweep()
            var pause = 0.9
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled else { return }
                family = Self.families[(Self.families.firstIndex(of: family)! + 1) % Self.families.count]
                pause = 2.6
            }
        }
    }

    // MARK: - Labels

    /// The schedule on show, or the period under the finger.
    private var reading: some View {
        VStack(spacing: 3) {
            Text(pickedBlock.map(title) ?? name(of: family))
                .font(.title2.weight(.semibold))
            Text(pickedBlock.map(times) ?? summary)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .fixedSize()
        // From one period to the next it keeps up with the finger.
        .contentTransition(.opacity)
        .animation(.easeOut(duration: 0.15), value: picked == nil)
        .animation(.easeOut(duration: 0.15), value: family)
    }

    private var families: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { familyButtons }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    familyButton(Self.families[0], fillsColumn: true)
                    familyButton(Self.families[1], fillsColumn: true)
                }
                GridRow {
                    familyButton(Self.families[2], fillsColumn: true)
                    familyButton(Self.families[3], fillsColumn: true)
                }
            }
            .fixedSize()
            VStack(spacing: 6) { familyButtons }
        }
        .padding(.horizontal, 12)
    }

    private var familyButtons: some View {
        ForEach(Self.families, id: \.self) { familyButton($0) }
    }

    private func familyButton(_ option: BellFamily, fillsColumn: Bool = false) -> some View {
        Button {
            isTouched = true
            guard family != option else { return }
            flow.feel.tick()
            family = option
        } label: {
            Text(name(of: option))
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 11)
                .frame(maxWidth: fillsColumn ? .infinity : nil, minHeight: 44)
        }
        .buttonStyle(OnboardingChoiceStyle(isSelected: family == option))
        .accessibilityAddTraits(family == option ? .isSelected : [])
    }

    @ViewBuilder private func mark(for block: Block) -> some View {
        if let number = block.id.periodNumber {
            Text(String(number))
        } else {
            Image(systemName: ScheduleStyle.icon(for: family == .pmAssembly ? .assembly : .activity))
                .imageScale(.small)
        }
    }

    private func name(of family: BellFamily) -> String {
        switch family {
        case .standard: "Standard"
        case .activityPeriod: "Activity"
        default: family.displayName
        }
    }

    /// What sets the schedule apart: the block it adds, or when it starts.
    private var summary: String {
        blocks.first { $0.id.periodNumber == nil }.map { "\(title(of: $0)) \(times(of: $0))" }
            ?? blocks.first.map { "First bell \(time($0.start))" } ?? ""
    }

    private func title(of block: Block) -> String {
        block.id.periodNumber.map { "\(PeriodID.ordinal($0)) Period" } ?? block.id.defaultDisplayName
    }

    private func times(of block: Block) -> String { "\(time(block.start)) – \(time(block.end))" }

    private func time(_ time: HourMinute) -> String {
        model.today.date(at: time).map { TimeDisplay.time($0, model.config.timeFormat, includesMeridiem: false) } ?? ""
    }

    // MARK: - The light

    private func touch(at point: CGPoint?, metrics: StageMetrics) {
        guard let point else { return pick(nil) }
        isTouched = true
        pick(block(at: (point.x - metrics.size.width / 2) / metrics.unit))
    }

    /// Runs a touch of its own across the day, as a finger would. With Reduce
    /// Motion there is no fingertip: the periods light up one after another.
    private func sweep() async {
        guard !Task.isCancelled else { return }
        let start = Date.now
        let time = 2.3
        var touch: CGPoint?
        if !reduceMotion {
            withAnimation(.easeOut(duration: 0.2)) { showsFingertip = true }
            // The curve is the one worked out below.
            withAnimation(.timingCurve(1 / 3, 0, 2 / 3, 1, duration: time)) { fingertipX = Self.reach.upperBound }
        }
        defer {
            withAnimation(.easeOut(duration: 0.25)) { showsFingertip = false }
            // However it ends, it lifts, unless a real finger has taken over.
            if flow.stage.touch == touch {
                flow.stage.setTouch(nil)
                pick(nil)
            }
        }
        while !Task.isCancelled, !isTouched, flow.scene == .day {
            let progress = Date.now.timeIntervalSince(start) / time
            guard progress < 1 else { return }
            let x = Self.reach.lowerBound + (Self.reach.upperBound - Self.reach.lowerBound) * progress * progress * (3 - 2 * progress)
            if !reduceMotion {
                touch = flow.stage.point(x, Self.fingerHeight)
                flow.stage.setTouch(touch)
            }
            pick(block(at: x), isFelt: false)
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func block(at x: Double) -> Int? {
        blocks.indices.min { abs(Double(middle(of: blocks[$0])) - x) < abs(Double(middle(of: blocks[$1])) - x) }
    }

    private func pick(_ index: Int?, isFelt: Bool = true) {
        guard index != picked else { return }
        if index != nil, isFelt { flow.feel.tick() }
        picked = index
        flow.stage.pick(segment: index)
    }

    private var lightDay: LightDay {
        let color: SIMD3<Float> = switch family {
        case .lateArrival: SIMD3(0.72, 0.22, 1)
        case .pmAssembly: SIMD3(1, 0.46, 0.08)
        case .activityPeriod: SIMD3(0.06, 0.70, 0.86)
        default: SIMD3(0.10, 0.80, 0.40)
        }
        return LightDay(segments: blocks.map {
            SIMD4(position($0.start), position($0.end), $0.id.periodNumber == nil ? 1 : 0.35, 0)
        }, color: color)
    }

    private func middle(of block: Block) -> Float { (position(block.start) + position(block.end)) / 2 }

    /// A time's place across the stage, on the Standard day's span so that a
    /// later start leaves the morning empty.
    private func position(_ time: HourMinute) -> Float {
        let standard = model.catalog.schedule(family: .standard)?.fullBlocks ?? blocks
        guard let first = standard.first?.start.totalMinutes, let last = standard.last?.end.totalMinutes,
              last > first else { return 0 }
        return Float(time.totalMinutes - first) / Float(last - first) * Float(Self.reach.upperBound - Self.reach.lowerBound)
            + Float(Self.reach.lowerBound)
    }
}
