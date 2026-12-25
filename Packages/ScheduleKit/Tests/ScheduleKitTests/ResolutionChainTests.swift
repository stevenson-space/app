import Testing
import Foundation
@testable import ScheduleKit

@Suite struct ResolutionChainTests {
    @Test func unlistedInSessionWeekdayIsStandardByDesign() {
        let timeline = resolveDay(day(2026, 9, 15), inputs: TestSupport.inputs())
        #expect(timeline.kind == .school)
        #expect(timeline.family == .standard)
        #expect(timeline.provenance == .defaultStandard)
        #expect(timeline.blocks.count == 8)
    }

    @Test func orientationDayIsStandardWithNote() {
        let timeline = resolveDay(day(2026, 8, 12), inputs: TestSupport.inputs())
        #expect(timeline.family == .standard)
        #expect(timeline.dayNote == "Freshman Orientation")
    }

    @Test func mapEntryBeatsDefault() throws {
        let map = try TestSupport.map(#"{"Late Arrival": ["9/18/2026"]}"#)
        let timeline = resolveDay(day(2026, 9, 18), inputs: TestSupport.inputs(map: map))
        #expect(timeline.family == .lateArrival)
        #expect(timeline.provenance == .remoteMap)
        #expect(timeline.blocks.first?.start == TestSupport.at(day(2026, 9, 18), 10, 30))
    }

    @Test func overrideBeatsMap() throws {
        let map = try TestSupport.map(#"{"Late Arrival": ["9/18/2026"]}"#)
        let overrides = [day(2026, 9, 18): DayOverride(
            day: day(2026, 9, 18), type: .bell(family: .standard))]
        let timeline = resolveDay(day(2026, 9, 18),
                                  inputs: TestSupport.inputs(map: map, overrides: overrides))
        #expect(timeline.family == .standard)
        #expect(timeline.provenance == .override)
    }

    @Test func overrideToNoSchoolAndAsync() {
        let target = day(2026, 10, 5)
        let noSchool = resolveDay(target, inputs: TestSupport.inputs(
            overrides: [target: DayOverride(day: target, type: .noSchool)]))
        #expect(noSchool.kind == .noSchool)
        #expect(noSchool.provenance == .override)

        let async = resolveDay(target, inputs: TestSupport.inputs(
            overrides: [target: DayOverride(day: target, type: .asynchronous)]))
        #expect(async.kind == .asynchronous)
        #expect(async.blocks.isEmpty)
    }

    @Test func mapBeatsBundledBreak() throws {
        // 12/22/2026 is inside winter break; a map entry still wins.
        let map = try TestSupport.map(#"{"Late Arrival": ["12/22/2026"]}"#)
        let timeline = resolveDay(day(2026, 12, 22), inputs: TestSupport.inputs(map: map))
        #expect(timeline.family == .lateArrival)
    }

    @Test func bundledBreaksBeatWeekdayDefaultAndWeekend() {
        let breakWeekday = resolveDay(day(2026, 12, 23), inputs: TestSupport.inputs())
        #expect(breakWeekday.kind == .breakDay(label: "Winter Break"))
        #expect(breakWeekday.provenance == .bundledBreak)

        // A Saturday inside the break reads "Winter Break", not "Weekend".
        let breakSaturday = resolveDay(day(2026, 12, 26), inputs: TestSupport.inputs())
        #expect(breakSaturday.kind == .breakDay(label: "Winter Break"))

        let spring = resolveDay(day(2027, 3, 24), inputs: TestSupport.inputs())
        #expect(spring.kind == .breakDay(label: "Spring Break"))
    }

    @Test func classesResumeAfterWinterBreak() {
        let inputs = TestSupport.inputs()
        let lastBreakDay = resolveDay(day(2027, 1, 4), inputs: inputs)
        #expect(lastBreakDay.kind == .breakDay(label: "Winter Break"))
        #expect(lastBreakDay.blocks.isEmpty)

        let nonAttendanceDay = resolveDay(day(2027, 1, 5), inputs: inputs)
        #expect(nonAttendanceDay.kind == .noSchool)
        #expect(nonAttendanceDay.scheduleLabel == "No School")
        #expect(nonAttendanceDay.dayNote == "Non-Attendance Day")
        #expect(nonAttendanceDay.provenance == .bundledNoSchool)
        #expect(!nonAttendanceDay.isSchoolDay)
        #expect(nonAttendanceDay.blocks.isEmpty)
        #expect(nonAttendanceDay.moments.isEmpty)

        let firstSchoolDay = resolveDay(day(2027, 1, 6), inputs: inputs)
        #expect(firstSchoolDay.kind == .school)
        #expect(firstSchoolDay.family == .standard)
        #expect(firstSchoolDay.provenance == .defaultStandard)
        #expect(firstSchoolDay.blocks.count == 8)
    }

    @Test func mapAndOverrideBeatBundledNonAttendanceDay() throws {
        let target = day(2027, 1, 5)
        let map = try TestSupport.map(#"{"Late Arrival": ["1/5/2027"]}"#)
        let mapped = resolveDay(target, inputs: TestSupport.inputs(map: map))
        #expect(mapped.kind == .school)
        #expect(mapped.family == .lateArrival)
        #expect(mapped.provenance == .remoteMap)

        let overridden = resolveDay(target, inputs: TestSupport.inputs(map: map, overrides: [
            target: DayOverride(day: target, type: .bell(family: .standard))
        ]))
        #expect(overridden.kind == .school)
        #expect(overridden.family == .standard)
        #expect(overridden.provenance == .override)
    }

    @Test func weekendsInSession() {
        let saturday = resolveDay(day(2026, 9, 19), inputs: TestSupport.inputs())
        #expect(saturday.kind == .weekend)
        let sunday = resolveDay(day(2026, 9, 20), inputs: TestSupport.inputs())
        #expect(sunday.kind == .weekend)
    }

    @Test func outsideYearNeverDefaultsToStandard() {
        #expect(resolveDay(day(2026, 7, 30), inputs: TestSupport.inputs()).kind == .outsideYear)
        #expect(resolveDay(day(2027, 6, 1), inputs: TestSupport.inputs()).kind == .outsideYear)
        #expect(resolveDay(day(2027, 5, 27), inputs: TestSupport.inputs()).kind == .outsideYear)
        // Last day of school is still in session.
        #expect(resolveDay(day(2027, 5, 26), inputs: TestSupport.inputs()).kind == .school)
    }

    @Test func mapWinsOutsideYearBounds() throws {
        let map = try TestSupport.map(#"{"Summer School": ["6/15/2027"]}"#)
        let timeline = resolveDay(day(2027, 6, 15), inputs: TestSupport.inputs(map: map))
        #expect(timeline.kind == .school)
        #expect(timeline.family == .summer)
        #expect(timeline.blocks.map(\.id) == ["summer"])
    }

    @Test func weekendInsideASummerSessionIsAWeekend() throws {
        // Mon 6/14/2027 through Fri 7/23/2027, after the school year ends.
        let map = try TestSupport.map(#"{"Summer School": ["6/14/2027-7/23/2027"]}"#)
        let inputs = TestSupport.inputs(map: map)
        #expect(resolveDay(day(2027, 6, 18), inputs: inputs).family == .summer)
        #expect(resolveDay(day(2027, 6, 19), inputs: inputs).kind == .weekend)
        #expect(resolveDay(day(2027, 6, 20), inputs: inputs).kind == .weekend)
        // A summer weekend outside the session is still summer break.
        #expect(resolveDay(day(2027, 7, 31), inputs: inputs).kind == .outsideYear)
    }

    @Test func mapWinsOverWeekend() throws {
        let map = try TestSupport.map(#"{"PM Assembly": ["9/19/2026"]}"#)
        let timeline = resolveDay(day(2026, 9, 19), inputs: TestSupport.inputs(map: map))
        #expect(timeline.kind == .school)
        #expect(timeline.family == .pmAssembly)
    }

    @Test func weekendInsideAnELearningRangeStaysAWeekend() throws {
        // Fri 1/15/2027 through Mon 1/18/2027: no Saturday morning alert.
        let map = try TestSupport.map(#"{"Asynchronous": ["1/15/2027-1/18/2027"]}"#)
        let inputs = TestSupport.inputs(map: map)
        #expect(resolveDay(day(2027, 1, 15), inputs: inputs).kind == .asynchronous)
        #expect(resolveDay(day(2027, 1, 16), inputs: inputs).kind == .weekend)
        #expect(resolveDay(day(2027, 1, 18), inputs: inputs).kind == .asynchronous)
    }

    @Test func asyncDayFromMap() throws {
        let map = try TestSupport.map(#"{"Asynchronous": ["11/13/2026"]}"#)
        let timeline = resolveDay(day(2026, 11, 13), inputs: TestSupport.inputs(map: map))
        #expect(timeline.kind == .asynchronous)
        #expect(timeline.scheduleLabel == "Asynchronous E-Learning Day")
        #expect(timeline.blocks.isEmpty)
        #expect(timeline.moments.isEmpty)
    }

    @Test func unknownTypeDegradedHonestly() throws {
        let map = try TestSupport.map(#"{"Wacky Hat Day": ["10/6/2026"]}"#)
        let timeline = resolveDay(day(2026, 10, 6), inputs: TestSupport.inputs(map: map))
        #expect(timeline.kind == .unknownType(name: "Wacky Hat Day"))
        #expect(timeline.scheduleLabel == "Wacky Hat Day")
        #expect(timeline.blocks.isEmpty)
    }
}
