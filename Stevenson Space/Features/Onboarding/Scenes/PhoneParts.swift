import ScheduleKit
import SwiftUI

// What the scenes that draw a phone in light lay over it.

/// Which part of the phone to look at. The scene goes through them by itself
/// until one is tapped.
struct PhoneScreenPicker<Screen: CaseIterable & Hashable & RawRepresentable<String>>: View where Screen.AllCases: RandomAccessCollection {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let selection: Screen
    let select: (Screen) -> Void

    var body: some View {
        // Side by side, the largest text would break in the middle of a word.
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            ForEach(Screen.allCases, id: \.self) { option in
                Button { select(option) } label: {
                    Text(option.rawValue)
                        .font(.footnote.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Screen.allCases.count > 2 ? 11 : 14)
                        .frame(minHeight: 44)
                }
                .buttonStyle(OnboardingChoiceStyle(isSelected: selection == option))
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
    }
}

/// The student's other apps, on the Home Screen.
struct PhoneApps: View {
    let metrics: StageMetrics

    var body: some View {
        let unit = metrics.unit
        ForEach(0..<8) { index in
            RoundedRectangle(cornerRadius: unit * 0.024, style: .continuous)
                .fill(.white.opacity(index < 4 ? 0.13 : 0.07))
                .frame(width: unit * 0.098, height: unit * 0.098)
                .position(metrics.point(-0.2085 + 0.139 * CGFloat(index % 4), index < 4 ? -0.005 : -0.150))
        }
    }
}

/// The date and time on the Lock Screen.
struct PhoneClock: View {
    @Environment(AppModel.self) private var model

    let time: Date
    let metrics: StageMetrics

    var body: some View {
        let unit = metrics.unit
        VStack(spacing: -unit * 0.01) {
            Text(TimeDisplay.shortDayLabel(model.nextSchoolDay?.day ?? model.today))
                .font(.system(size: unit * 0.042, weight: .semibold))
                .foregroundStyle(Color(red: 0.87, green: 0.92, blue: 1))
            Text(TimeDisplay.time(time, model.config.timeFormat, includesMeridiem: false))
                .font(.system(size: unit * 0.19, weight: .medium, design: .rounded))
                .monospacedDigit()
        }
        .position(metrics.point(0, 0.205))
    }
}

/// Drops something in from above the page, close to the eye, onto its place.
struct Landing: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let hasLanded: Bool
    let height: CGFloat

    func body(content: Content) -> some View {
        content
            .scaleEffect(hasLanded || reduceMotion ? 1 : 1.5)
            .offset(y: hasLanded || reduceMotion ? 0 : -height)
            .blur(radius: hasLanded || reduceMotion ? 0 : 6)
            .opacity(hasLanded ? 1 : 0)
    }
}
