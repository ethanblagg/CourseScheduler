import ClassPlannerCore
import SwiftUI

private struct CheckedPlan {
    let input: PlanInput
    let outcome: ScheduleOutcome
}

struct SchedulesView: View {
    @Environment(Router.self) private var router
    @Bindable var plan: Plan
    @State private var checked: CheckedPlan?
    @State private var currentKey: ScheduleKey?

    var body: some View {
        let readiness = plan.readiness
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch readiness {
                case .empty:
                    ScreenTitle(text: "Schedules")
                    Text("Add a course").foregroundStyle(.secondary)
                case .incomplete:
                    ScreenTitle(text: "Schedules")
                    if let entry = plan.firstUnfinished {
                        Button {
                            router.path.append(entry.route)
                        } label: {
                            Text("Finish \(entry.title)").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                case .ready(let input):
                    if let checked, checked.input == input {
                        result(checked.outcome, input: input)
                    } else {
                        ScreenTitle(text: "Schedules")
                        ProgressView("Checking schedules")
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: readiness) {
            guard case .ready(let input) = readiness,
                  let outcome = try? await ScheduleSearch.outcome(for: input) else { return }
            checked = CheckedPlan(input: input, outcome: outcome)
        }
    }

    @ViewBuilder
    private func result(_ outcome: ScheduleOutcome, input: PlanInput) -> some View {
        switch outcome {
        case .noCourses:
            ScreenTitle(text: "Schedules")
            Text("Add a course").foregroundStyle(.secondary)
        case .inconclusive:
            ScreenTitle(text: outcome.headline)
            Label("The search stopped before finding a schedule, so none are shown. Removing sections may make it small enough to check.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        case .noneFit(let explanation):
            NoFitView(plan: plan, explanation: explanation)
        case .schedules(let results):
            ScheduleBrowser(plan: plan, input: input, results: results, currentKey: $currentKey)
        }
    }
}

private struct ScreenTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.largeTitle.bold())
            .accessibilityAddTraits(.isHeader)
    }
}

private struct ScheduleBrowser: View {
    @Bindable var plan: Plan
    let input: PlanInput
    let results: ScheduleResults
    @Binding var currentKey: ScheduleKey?
    @AppStorage(CalendarSettings.scheduleOrder) private var orderName = ScheduleOrder.fewestDays.storageName

    var body: some View {
        let order = ScheduleOrder(storageName: orderName)
        let list = results.ordered(by: order, starred: plan.starredSchedules, in: input)
        let index = list.firstIndex { $0.key == currentKey } ?? 0
        if list.indices.contains(index) {
            let schedule = list[index]
            let starred = plan.starredSchedules.contains(schedule.key)
            VStack(alignment: .leading, spacing: 14) {
                ScreenTitle(text: ScheduleOutcome.schedules(results).headline)
                if results.totalCount > 1 {
                    Picker("Sort", selection: $orderName) {
                        ForEach(ScheduleOrder.allCases, id: \.storageName) { Text($0.title).tag($0.storageName) }
                    }
                    .pickerStyle(.segmented)
                }
                limitNote(shown: list.count)
                if list.count > 1 {
                    pager(index: index, count: list.count, starred: starred, list: list)
                }
                SummaryCard(summary: schedule.summary)
                CalendarPanel(plan: plan, events: plan.events(for: schedule))
                ChosenSections(plan: plan, schedule: schedule)
            }
            .onChange(of: schedule.key, initial: true) { _, key in currentKey = key }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(starred ? "Unstar schedule" : "Star schedule", systemImage: starred ? "star.fill" : "star") {
                        if starred {
                            plan.starredSchedules.removeAll { $0 == schedule.key }
                        } else {
                            plan.starredSchedules.append(schedule.key)
                        }
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(starred ? Color.yellow : Color.accentColor)
                }
            }
        }
    }

    @ViewBuilder
    private func limitNote(shown: Int) -> some View {
        if !results.isExhaustive {
            Label("The search stopped early, so other schedules may exist.", systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else if results.totalCount > results.keptCount {
            Text("Showing the best \(results.keptCount) of \(results.totalCount).")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func pager(index: Int, count: Int, starred: Bool, list: [Schedule]) -> some View {
        HStack {
            Button("Previous schedule", systemImage: "chevron.left") { currentKey = list[index - 1].key }
                .disabled(index == 0)
            Spacer()
            HStack(spacing: 6) {
                if starred {
                    Image(systemName: "star.fill").foregroundStyle(.yellow).accessibilityHidden(true)
                }
                Text("\(index + 1) of \(count)")
                    .monospacedDigit()
                    .accessibilityLabel("Schedule \(index + 1) of \(count)\(starred ? ", starred" : "")")
            }
            Spacer()
            Button("Next schedule", systemImage: "chevron.right") { currentKey = list[index + 1].key }
                .disabled(index == count - 1)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

private struct SummaryCard: View {
    @AppStorage(CalendarSettings.weekStart) private var weekStart = Weekday.monday
    let summary: ScheduleSummary

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .topLeading)], alignment: .leading, spacing: 12) {
            stat("Days on campus", "\(summary.campusDayCount)", detail: TimeText.days(summary.campusDays, weekStart: weekStart))
            stat("Gaps between classes", summary.gapMinutes == 0 ? "None" : TimeText.duration(summary.gapMinutes))
            stat("First class", TimeText.clock(summary.firstStartMinute))
            stat("Last class", TimeText.clock(summary.lastEndMinute))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
    }

    private func stat(_ label: String, _ value: String, detail: String = "") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
            if !detail.isEmpty {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ChosenSections: View {
    @Environment(Router.self) private var router
    let plan: Plan
    let schedule: Schedule

    private var chosen: [(course: Course, section: CourseSection)] {
        schedule.selections.compactMap { selection in
            guard let course = plan.courses.first(where: { $0.id == selection.courseID }),
                  let section = course.sections.first(where: { $0.id == selection.sectionID }) else { return nil }
            return (course, section)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Sections")
                .font(.footnote.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(chosen, id: \.section.id) { entry in
                    Button {
                        router.path.append(.course(entry.course, isNew: false))
                    } label: {
                        row(entry.course, entry.section)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edit course")
                    if entry.section.id != chosen.last?.section.id {
                        Divider().padding(.leading, 38)
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
        }
    }

    private func row(_ course: Course, _ section: CourseSection) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Swatch(color: course.color, striped: false)
                .frame(width: 12, height: 12)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(course.title) · Section \(section.label)")
                    .font(.headline)
                ForEach(section.orderedMeetings) { meeting in
                    if let time = meeting.weeklyTime {
                        Text([meeting.label, TimeText.summary(time)].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 5)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(.rect)
    }
}

private struct NoFitView: View {
    @Bindable var plan: Plan
    let explanation: NoFitExplanation

    var body: some View {
        let report = plan.noFitReport(for: explanation)
        ScreenTitle(text: "No schedule fits")
        if report.reasons.isEmpty {
            Text("No combination of sections fits.")
                .foregroundStyle(.secondary)
        } else {
            ForEach(report.reasons) { ReasonCard(plan: plan, reason: $0) }
            Text("Other conflicts may remain after these are fixed.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if !report.events.isEmpty {
            Label("Conflicting times, not a schedule", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)
            CalendarPanel(plan: plan, events: report.events, highlights: report.overlaps)
        }
    }
}

private struct ReasonCard: View {
    @Environment(Router.self) private var router
    let plan: Plan
    let reason: NoFitReason
    @State private var showingAll = false
    private let collapsedCount = 4

    private var courses: [Course] {
        reason.courseIDs.compactMap { id in plan.courses.first { $0.id == id } }
    }

    private var blockers: [UnavailableTime] {
        reason.unavailableIDs.compactMap { id in plan.unavailableTimes.first { $0.id == id } }
    }

    private var title: String {
        let names = courses.map(\.title)
        guard let course = courses.first, names.count == 1 else {
            return "\(names.formatted(.list(type: .and))) don't fit together"
        }
        if reason.lines.isEmpty { return "\(course.title) has no sections" }
        if course.sections.count == 1 { return "\(course.title) overlaps \(blockers.map(\.title).formatted(.list(type: .and)))" }
        return "Every \(course.title) section is blocked"
    }

    var body: some View {
        let lines = showingAll ? reason.lines : Array(reason.lines.prefix(collapsedCount))
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.red)
                .accessibilityAddTraits(.isHeader)
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(describe(line.meeting))
                        .font(.subheadline.weight(.medium))
                    Text("overlaps \(describe(line.other))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if reason.lines.count > collapsedCount {
                Button(showingAll ? "Show fewer" : "Show all \(reason.lines.count)") { showingAll.toggle() }
                    .font(.subheadline)
                    .frame(minHeight: 44)
            }
            ForEach(courses) { course in
                editButton("Edit \(course.title)") { router.path.append(.course(course, isNew: false)) }
            }
            ForEach(blockers) { time in
                editButton("Edit \(time.title)") { router.path.append(.unavailable(time, isNew: false)) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
    }

    private func editButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private func describe(_ event: PlannerEvent) -> String {
        let name = event.isClass ? [event.title, event.meetingDetail].filter { !$0.isEmpty }.joined(separator: " · ") : event.title
        return "\(name), \(TimeText.summary(event.time))"
    }
}

private struct CalendarPanel: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case week = "Week"
        case agenda = "Agenda"
        var id: String { rawValue }
    }

    let plan: Plan
    let events: [PlannerEvent]
    var highlights: [TimeOverlap] = []
    @State private var mode = Mode.week
    @State private var selected: PlannerEvent?
    @State private var showingOptions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Picker("View", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
                Spacer()
                Button { showingOptions = true } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Calendar options")
            }
            switch mode {
            case .week: WeekCalendar(events: events, highlights: highlights) { selected = $0 }
            case .agenda: AgendaList(events: events) { selected = $0 }
            }
        }
        .sheet(item: $selected) { EventDetail(plan: plan, event: $0) }
        .sheet(isPresented: $showingOptions) { CalendarOptions() }
    }
}
