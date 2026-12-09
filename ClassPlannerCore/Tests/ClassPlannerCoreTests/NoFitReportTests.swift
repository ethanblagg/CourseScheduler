import Foundation
import SwiftData
import Testing
@testable import ClassPlannerCore

@MainActor
private struct Scenario {
    let context: ModelContext
    let plan: Plan

    init() throws {
        context = ModelContext(try PlannerStore.makeContainer(inMemory: true))
        plan = Plan(name: "Fall 2026")
        context.insert(plan)
    }

    func set(_ fields: some WeeklyTimeFields, _ days: [Weekday], _ start: Int, _ end: Int) {
        fields.weekdays = Weekdays(days: days)
        fields.startMinute = start
        fields.endMinute = end
    }

    func course(_ code: String, _ sections: [[(String, [Weekday], Int, Int)]]) -> Course {
        let course = plan.addCourse()
        course.code = code
        for (index, meetings) in sections.enumerated() {
            let section = index == 0 ? course.orderedSections[0] : course.addSection()
            for (offset, meeting) in meetings.enumerated() {
                let entry = offset == 0 ? section.orderedMeetings[0] : section.addMeeting()
                entry.label = meeting.0
                set(entry, meeting.1, meeting.2, meeting.3)
            }
        }
        return course
    }

    func unavailable(_ name: String, _ days: [Weekday], _ start: Int, _ end: Int) -> UnavailableTime {
        let time = plan.addUnavailableTime()
        time.name = name
        set(time.orderedSlots[0], days, start, end)
        return time
    }

    func noFit() throws -> NoFitExplanation {
        guard case .ready(let input) = plan.readiness, case .noneFit(let explanation) = try ScheduleSearch.run(input) else {
            Issue.record("Expected no schedule to fit")
            throw CancellationError()
        }
        return explanation
    }
}

@MainActor
struct NoFitReportTests {
    @Test func aRequiredLabThatMeetsWorkNamesTheLabAndWork() throws {
        let s = try Scenario()
        let chemistry = s.course("CHEM 101", [[("Lecture", [.monday], 540, 600), ("Lab", [.tuesday], 900, 960)]])
        let work = s.unavailable("Work", [.tuesday], 840, 1020)
        s.set(work.addSlot(), [.friday], 540, 600)
        let report = s.plan.noFitReport(for: try s.noFit())

        let reason = try #require(report.reasons.first)
        #expect(report.reasons.count == 1 && reason.courseIDs == [chemistry.id] && reason.unavailableIDs == [work.id])
        #expect(reason.lines.count == 1)
        #expect(reason.lines[0].meeting.meetingLabel == "Lab" && reason.lines[0].other.name == "Work")
        #expect(reason.lines[0].overlap == TimeOverlap(days: Weekdays(days: [.tuesday]), startMinute: 900, endMinute: 960))
        #expect(report.events.count == 2 && report.events.allSatisfy(\.isConflict))
        #expect(report.overlaps == [reason.lines[0].overlap])
    }

    @Test func coursesThatCannotShareTheWeekAreBothNamedWithEveryClash() throws {
        let s = try Scenario()
        let english = s.course("ENGL 100", [[("Lecture", [.monday], 540, 600)], [("Lecture", [.monday], 600, 660)]])
        let math = s.course("MATH 120", [[("Lecture", [.monday], 570, 630)]])
        _ = s.course("ART 100", [[("Studio", [.friday], 540, 600)]])
        let report = s.plan.noFitReport(for: try s.noFit())

        let reason = try #require(report.reasons.first)
        #expect(report.reasons.count == 1 && reason.courseIDs == [english.id, math.id] && reason.unavailableIDs.isEmpty)
        #expect(reason.lines.map { "\($0.meeting.code)-\($0.meeting.sectionLabel) × \($0.other.code)-\($0.other.sectionLabel)" } == ["ENGL 100-01 × MATH 120-01", "ENGL 100-02 × MATH 120-01"])
        #expect(Set(report.events.map(\.id)).count == 3)
        #expect(!report.events.contains { $0.code == "ART 100" })
    }

    @Test func aClashBetweenCoursesAndWorkAreBothReported() throws {
        let s = try Scenario()
        _ = s.course("ENGL 100", [[("Lecture", [.monday], 540, 600)], [("Lecture", [.tuesday], 540, 600)]])
        _ = s.course("MATH 120", [[("Lecture", [.monday], 570, 630)], [("Lecture", [.tuesday], 570, 630)]])
        _ = s.unavailable("Work", [.tuesday], 540, 660)
        let report = s.plan.noFitReport(for: try s.noFit())
        let reason = try #require(report.reasons.first)
        #expect(Set(reason.lines.map { $0.other.isClass ? "class" : $0.other.name }) == ["class", "Work"])
    }

    @Test func eachSectionOfABlockedCourseIsListed() throws {
        let s = try Scenario()
        let chemistry = s.course("CHEM 101", [[("Lecture", [.tuesday], 900, 960)], [("Lecture", [.tuesday], 870, 930)]])
        _ = s.unavailable("Work", [.tuesday], 840, 1020)
        let reason = try #require(s.plan.noFitReport(for: try s.noFit()).reasons.first)
        #expect(reason.courseIDs == [chemistry.id])
        #expect(reason.lines.map(\.meeting.sectionLabel) == ["01", "02"])
    }

    @Test func aReportOfNothingKnownIsEmpty() {
        let report = Plan(name: "Empty").noFitReport(for: NoFitExplanation(conflictingCourseSets: [], clashes: []))
        #expect(report.reasons.isEmpty && report.events.isEmpty && report.overlaps.isEmpty)
    }

    @Test func schedulingEditsChangeTheInputButColorsDoNot() throws {
        let s = try Scenario()
        let math = s.course("MATH 120", [[("Lecture", [.monday], 540, 600)]])
        let before = s.plan.readiness
        math.color = .purple
        #expect(s.plan.readiness == before)
        s.set(math.orderedSections[0].orderedMeetings[0], [.monday], 600, 660)
        #expect(s.plan.readiness != before)
    }

    @Test func unfinishedEntriesAreIncompleteNotNoFit() throws {
        let s = try Scenario()
        _ = s.course("MATH 120", [[("Lecture", [.monday], 540, 600)]])
        let unfinished = s.plan.addCourse()
        guard case .incomplete(let entries) = s.plan.readiness else {
            Issue.record("Expected incomplete input")
            return
        }
        #expect(entries == [.course(unfinished.id)])
    }
}
