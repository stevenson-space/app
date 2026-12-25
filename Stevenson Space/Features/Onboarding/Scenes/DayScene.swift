import ScheduleKit
import SwiftUI

/// A school day as curtains of light, one per period, from the real bell
/// tables. It runs through the schedules by itself until it is touched; a
/// finger across it reads off each period.
struct DayScene: View {
    private static let families: [BellFamily] = [.standard, .lateArrival, .pmAssembly, .activityPeriod]
    private static let height: CGFloat = 0.72

    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var family = BellFamily.standard
    @State private var picked: Int?
    @State private var isTouched = false

    private var blocks: [Block] { model.catalog.schedule(family: family)?.fullBlocks ?? [] }
    /// The block picked out, which a schedule with fewer of them may not have.
    private var pickedBlock: Block? { picked.flatMap { blocks.indices.contains($0) ? blocks[$0] : nil } }

    var body: some View {
        OnboardingPage(height: Self.height, stageTouch: touch) { metrics in
            ZStack {
                reading
                    .position(metrics.point(0, 0.33))
                ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                    mark(for: block)
                        .font(.system(size: max(metrics.unit * 0.038, 11), weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(picked == nil || picked == index ? 0.95 : 0.4))
                        .position(metrics.point(CGFloat(middle(of: block)), -0.255))
                }
                .transition(.opacity)
                .id(family)
            }
            .animation(.easeInOut(duration: 0.35), value: family)
            .arrives(after: 0.55)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name(of: family)) bell schedule")
            .accessibilityValue(pickedBlock.map { "\(title(of: $0)), \(times(of: $0))" } ?? firstBell)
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
                .arrives(after: 0.95)
        }
        .onChange(of: family, initial: true) {
            picked = nil
            flow.stage.pick(segment: nil)
            flow.stage.show(lightDay)
        }
        .onDisappear { flow.stage.pick(segment: nil) }
        .task(id: isTouched) {
            guard !isTouched, !reduceMotion, !voiceOver else { return }
            try? await Task.sleep(for: .seconds(1.4))
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.6))
                guard !Task.isCancelled else { return }
                family = Self.families[(Self.families.firstIndex(of: family)! + 1) % Self.families.count]
            }
        }
    }

    // MARK: - Labels

    /// The schedule on show, or the period under the finger.
    private var reading: some View {
        VStack(spacing: 3) {
            Text(pickedBlock.map(title) ?? name(of: family))
                .font(.title2.weight(.semibold))
            Text(pickedBlock.map(times) ?? firstBell)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .fixedSize()
        .contentTransition(.opacity)
        .animation(.easeOut(duration: 0.15), value: picked)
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

    private var firstBell: String {
        blocks.first.map { "First bell \(time($0.start))" } ?? ""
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
        let x = Float((point.x - metrics.size.width / 2) / metrics.unit)
        pick(blocks.indices.min { abs(middle(of: blocks[$0]) - x) < abs(middle(of: blocks[$1]) - x) })
    }

    private func pick(_ index: Int?) {
        guard index != picked else { return }
        if index != nil { flow.feel.tick() }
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
        return Float(time.totalMinutes - first) / Float(last - first) * 0.86 - 0.43
    }
}
