import Foundation

public struct ConflictLine: Hashable, Sendable, Identifiable {
    public let meeting: PlannerEvent
    public let other: PlannerEvent
    public let overlap: TimeOverlap

    public var id: String { "\(meeting.id.uuidString)-\(other.id.uuidString)" }
}

public struct NoFitReason: Hashable, Sendable, Identifiable {
    public let courseIDs: [UUID]
    public let unavailableIDs: [UUID]
    public let lines: [ConflictLine]

    public var id: [UUID] { courseIDs }
}

public struct NoFitReport: Hashable, Sendable {
    public let reasons: [NoFitReason]
    public let events: [PlannerEvent]
    public let overlaps: [TimeOverlap]
}

extension Plan {
    public func noFitReport(for explanation: NoFitExplanation) -> NoFitReport {
        var classes: [UUID: (event: PlannerEvent, rank: [Int])] = [:]
        for (courseRank, course) in orderedCourses.enumerated() {
            for (sectionRank, section) in course.orderedSections.enumerated() {
                for (meetingRank, meeting) in section.orderedMeetings.enumerated() {
                    guard let time = meeting.weeklyTime else { continue }
                    classes[meeting.id] = (classEvent(course, section, meeting, time), [courseRank, sectionRank, meetingRank])
                }
            }
        }
        var slots: [UUID: (event: PlannerEvent, rank: [Int])] = [:]
        for (blockedRank, blocked) in orderedUnavailableTimes.enumerated() {
            for (slotRank, slot) in blocked.orderedSlots.enumerated() {
                guard let time = slot.weeklyTime else { continue }
                slots[slot.id] = (unavailableEvent(blocked, slot, time), [blockedRank, slotRank])
            }
        }
        func flagged(_ event: PlannerEvent) -> PlannerEvent {
            var copy = event
            copy.isConflict = true
            return copy
        }

        let reasons = explanation.conflictingCourseSets.map { courseIDs -> NoFitReason in
            let members = Set(courseIDs)
            let ranked: [(line: ConflictLine, rank: [Int])] = explanation.clashes.compactMap { clash in
                guard members.contains(clash.meeting.courseID), let meeting = classes[clash.meeting.meetingID] else { return nil }
                switch clash.other {
                case .meeting(let ref):
                    guard members.contains(ref.courseID), let other = classes[ref.meetingID] else { return nil }
                    let (first, second) = meeting.rank.lexicographicallyPrecedes(other.rank) ? (meeting, other) : (other, meeting)
                    return (ConflictLine(meeting: flagged(first.event), other: flagged(second.event), overlap: clash.overlap), first.rank + [0] + second.rank)
                case .unavailable(_, let slotID):
                    guard let other = slots[slotID] else { return nil }
                    return (ConflictLine(meeting: flagged(meeting.event), other: flagged(other.event), overlap: clash.overlap), meeting.rank + [1] + other.rank)
                }
            }
            let lines = ranked.sorted { $0.rank.lexicographicallyPrecedes($1.rank) }.map(\.line)
            var blockedIDs: [UUID] = []
            for line in lines {
                if case .unavailable(let id, _) = line.other.kind, !blockedIDs.contains(id) { blockedIDs.append(id) }
            }
            return NoFitReason(courseIDs: courseIDs, unavailableIDs: blockedIDs, lines: lines)
        }

        var seen = Set<UUID>()
        var events: [PlannerEvent] = []
        var overlaps: [TimeOverlap] = []
        for line in reasons.flatMap(\.lines) {
            for event in [line.meeting, line.other] where seen.insert(event.id).inserted { events.append(event) }
            if !overlaps.contains(line.overlap) { overlaps.append(line.overlap) }
        }
        return NoFitReport(reasons: reasons, events: events, overlaps: overlaps)
    }
}
