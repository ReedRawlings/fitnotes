import Foundation
import SwiftData

// MARK: - StatsService
public final class StatsService {
    public static let shared = StatsService()
    private init() {}
    
    // MARK: - Weeks Active (Current Streak)

    /// Consecutive calendar weeks with at least one workout that has exercises.
    /// The current week is still in progress, so an empty current week doesn't break the
    /// streak: counting then starts from last week and runs back to the first empty week.
    public func getWeeksActiveStreak(workouts: [Workout], now: Date = Date(), calendar: Calendar = .current) -> Int {
        let dates = workouts.filter { !$0.exercises.isEmpty }.map(\.date)
        return weeksActiveStreak(workoutDates: dates, now: now, calendar: calendar)
    }

    /// Streak logic on plain dates, so it can be unit-tested without a model container.
    func weeksActiveStreak(workoutDates: [Date], now: Date, calendar: Calendar) -> Int {
        let activeWeeks = Set(workoutDates.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start })
        guard !activeWeeks.isEmpty,
              var weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return 0 }

        func previousWeekStart(_ start: Date) -> Date? {
            guard let dayBefore = calendar.date(byAdding: .day, value: -1, to: start) else { return nil }
            return calendar.dateInterval(of: .weekOfYear, for: dayBefore)?.start
        }

        if !activeWeeks.contains(weekStart) {
            guard let lastWeek = previousWeekStart(weekStart) else { return 0 }
            weekStart = lastWeek
        }

        var streak = 0
        while activeWeeks.contains(weekStart) {
            streak += 1
            guard let previous = previousWeekStart(weekStart) else { break }
            weekStart = previous
        }
        return streak
    }

    // MARK: - Period-to-Date Volume

    /// Volume (kg) for the current week or month so far, and for the previous one up to the
    /// same day. Comparing to the same point keeps an early-week number from looking like a drop.
    public struct PeriodVolume: Equatable {
        public let current: Double
        public let previous: Double

        /// Percent change from the previous period, or nil when there's nothing to compare with.
        public var changePercent: Double? {
            guard previous > 0 else { return nil }
            return (current - previous) / previous * 100
        }
    }

    /// Start of the previous week or month: the earliest date `periodToDateVolume` reads.
    public func previousPeriodStart(_ period: Calendar.Component, now: Date = Date(), calendar: Calendar = .current) -> Date {
        let currentStart = calendar.dateInterval(of: period, for: now)?.start ?? calendar.startOfDay(for: now)
        return calendar.date(byAdding: period, value: -1, to: currentStart) ?? currentStart
    }

    /// Completed-set volume (kg) for this `period` (.weekOfYear or .month) through today,
    /// and for the previous period through the same day.
    public func periodToDateVolume(sets: [WorkoutSet], period: Calendar.Component, now: Date = Date(), calendar: Calendar = .current) -> PeriodVolume {
        let today = calendar.startOfDay(for: now)
        guard let currentStart = calendar.dateInterval(of: period, for: now)?.start,
              let currentEnd = calendar.date(byAdding: .day, value: 1, to: today),
              let previousStart = calendar.date(byAdding: period, value: -1, to: currentStart),
              let sameDayLastPeriod = calendar.date(byAdding: period, value: -1, to: today),
              let dayAfter = calendar.date(byAdding: .day, value: 1, to: sameDayLastPeriod) else {
            return PeriodVolume(current: 0, previous: 0)
        }
        // E.g. on Mar 31 the same day last month is Feb 28; never read into the current period.
        let previousEnd = min(dayAfter, currentStart)

        var current = 0.0
        var previous = 0.0
        for set in sets where set.isCompleted {
            guard let weight = set.weight, let reps = set.reps else { continue }
            let volume = WeightUnitConverter.volumeInKg(weight, reps: reps, unit: set.unit)
            if set.date >= currentStart && set.date < currentEnd {
                current += volume
            } else if set.date >= previousStart && set.date < previousEnd {
                previous += volume
            }
        }
        return PeriodVolume(current: current, previous: previous)
    }

    // MARK: - Records

    /// The score a set competes on for a personal record: its weight in kg, or its reps for a
    /// reps-only exercise. Shared with the in-workout trophy so both agree on what a record is.
    public static func recordScore(_ set: WorkoutSet, isRepsOnly: Bool) -> Double? {
        if isRepsOnly {
            return set.reps.map(Double.init)
        }
        guard let weight = set.weight, weight > 0, (set.reps ?? 0) > 0 else { return nil }
        return WeightUnitConverter.toKg(weight, from: set.unit)
    }

    /// True when today's best completed set beats every earlier completed set. An exercise
    /// with no history has nothing to beat, so its first session is not a record.
    public static func isNewRecord(todaySets: [WorkoutSet], earlierSets: [WorkoutSet], isRepsOnly: Bool) -> Bool {
        let best = todaySets.filter(\.isCompleted).compactMap { recordScore($0, isRepsOnly: isRepsOnly) }.max()
        let previousBest = earlierSets.filter(\.isCompleted).compactMap { recordScore($0, isRepsOnly: isRepsOnly) }.max()
        guard let best, let previousBest else { return false }
        return best > previousBest
    }

    // MARK: - Weight Comparisons

    /// Everyday things to compare a week's volume with. Weights are rounded typical values,
    /// good enough for "about"; they are not precise measurements.
    public struct WeightComparison: Equatable {
        public let singular: String
        public let plural: String
        public let kg: Double
    }

    public static let weightComparisons: [WeightComparison] = [
        WeightComparison(singular: "a fridge", plural: "fridges", kg: 100),
        WeightComparison(singular: "a motorcycle", plural: "motorcycles", kg: 200),
        WeightComparison(singular: "a grand piano", plural: "grand pianos", kg: 450),
        WeightComparison(singular: "a dairy cow", plural: "dairy cows", kg: 700),
        WeightComparison(singular: "a small car", plural: "small cars", kg: 1_200),
        WeightComparison(singular: "a hippo", plural: "hippos", kg: 1_500),
        WeightComparison(singular: "a pickup truck", plural: "pickup trucks", kg: 2_500),
        WeightComparison(singular: "an African elephant", plural: "African elephants", kg: 6_000),
        WeightComparison(singular: "a T. rex", plural: "T. rexes", kg: 8_000),
        WeightComparison(singular: "a school bus", plural: "school buses", kg: 11_000),
        WeightComparison(singular: "a blue whale", plural: "blue whales", kg: 150_000),
    ]

    /// "a grand piano" or "3 pickup trucks": the heaviest thing that fits in `kg`, with a whole
    /// count. Nil when `kg` is lighter than the lightest thing on the list.
    public func weightComparisonPhrase(forKg kg: Double) -> String? {
        guard let item = Self.weightComparisons.last(where: { $0.kg <= kg }) else { return nil }
        let count = Int((kg / item.kg).rounded())
        return count <= 1 ? item.singular : "\(count) \(item.plural)"
    }

    // MARK: - Total Volume
    
    /// Calculates total completed volume (weight × reps) for all time from workout sets
    /// Only includes sets that have both weight and reps values
    public func getTotalVolume(allSets: [WorkoutSet]) -> Double {
        return allSets.filter { $0.isCompleted }.reduce(0) { total, set in
            guard let weight = set.weight, let reps = set.reps else {
                return total
            }
            // Convert weight to kg before calculating volume
            return total + WeightUnitConverter.volumeInKg(weight, reps: reps, unit: set.unit)
        }
    }
    
    /// Formats large numbers with SI units (K, M, B)
    public func formatVolume(_ volume: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 1
        
        switch volume {
        case 0:
            return "0"
        case 1..<1_000:
            return formatNumber(volume)
        case 1_000..<1_000_000:
            return "\(formatter.string(from: NSNumber(value: volume / 1_000)) ?? "0")K"
        case 1_000_000..<1_000_000_000:
            return "\(formatter.string(from: NSNumber(value: volume / 1_000_000)) ?? "0")M"
        default:
            return "\(formatter.string(from: NSNumber(value: volume / 1_000_000_000)) ?? "0")B"
        }
    }
    
    private func formatNumber(_ number: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = number.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 1
        return formatter.string(from: NSNumber(value: number)) ?? "0"
    }
    
    // MARK: - Days Since Last Lift

    /// Days since the most recent workout that has exercises. Empty workouts (for example
    /// one opened today with nothing added yet) are skipped instead of hiding older ones.
    public func getDaysSinceLastLift(workouts: [Workout], now: Date = Date(), calendar: Calendar = .current) -> String {
        let dates = workouts.filter { !$0.exercises.isEmpty }.map(\.date)
        return daysSinceLastLiftText(workoutDates: dates, now: now, calendar: calendar)
    }

    func daysSinceLastLiftText(workoutDates: [Date], now: Date, calendar: Calendar) -> String {
        guard let mostRecent = workoutDates.max() else { return "Never" }

        let today = calendar.startOfDay(for: now)
        let workoutDay = calendar.startOfDay(for: mostRecent)
        guard let days = calendar.dateComponents([.day], from: workoutDay, to: today).day else {
            return "Never"
        }

        switch days {
        case ...0: return "Today"
        case 1: return "1 day"
        default: return "\(days) days"
        }
    }
}


// MARK: - Workout Summary

/// What the summary sheet shows after Finish Workout. All volumes are in kg.
public struct WorkoutSummary {
    public let workoutName: String
    public let completedSets: Int
    public let volumeKg: Double
    /// Volume of the last earlier session of the same routine, when there is one.
    public let previousRoutineVolumeKg: Double?
    /// Exercises whose best set today beat every earlier set (same rule as the trophy badge).
    public let newRecords: Int
    public let week: StatsService.PeriodVolume
    public let month: StatsService.PeriodVolume

    /// Percent change against the last session of the same routine.
    public var routineChangePercent: Double? {
        guard let previous = previousRoutineVolumeKg, previous > 0 else { return nil }
        return (volumeKg - previous) / previous * 100
    }

    /// True when this month so far is ahead of last month at the same date.
    public var isMonthAhead: Bool {
        month.previous > 0 && month.current > month.previous
    }
}

extension StatsService {

    /// Completed sets logged on the workout's day for the workout's exercises.
    /// Sets are grouped by exercise and day (not by workout), as everywhere else in the app.
    private func completedSets(for workout: Workout, modelContext: ModelContext) -> [UUID: [WorkoutSet]] {
        var result: [UUID: [WorkoutSet]] = [:]
        for exerciseId in Set(workout.exercises.map(\.exerciseId)) {
            result[exerciseId] = ExerciseService.shared
                .getSetsByDate(exerciseId: exerciseId, date: workout.date, modelContext: modelContext)
                .filter(\.isCompleted)
        }
        return result
    }

    private func volumeKg(_ sets: [WorkoutSet]) -> Double {
        ExerciseService.shared.calculateVolumeFromSets(sets)
    }

    /// The most recent earlier session of the same routine that has completed volume.
    private func previousRoutineVolume(for workout: Workout, modelContext: ModelContext) -> Double? {
        guard workout.routineTemplateId != nil else { return nil }
        let routineId: UUID? = workout.routineTemplateId
        let dayStart = Calendar.current.startOfDay(for: workout.date)
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate<Workout> { $0.routineTemplateId == routineId && $0.date < dayStart },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchLimit = 10
        let earlier = (try? modelContext.fetch(descriptor)) ?? []
        for previous in earlier {
            let volume = completedSets(for: previous, modelContext: modelContext).values.reduce(0) { $0 + volumeKg($1) }
            if volume > 0 { return volume }
        }
        return nil
    }

    public func makeWorkoutSummary(for workout: Workout, now: Date = Date(), modelContext: ModelContext) -> WorkoutSummary {
        let calendar = Calendar.current
        let setsByExercise = completedSets(for: workout, modelContext: modelContext)
        let dayStart = calendar.startOfDay(for: workout.date)

        var newRecords = 0
        for (exerciseId, todaySets) in setsByExercise where !todaySets.isEmpty {
            let isRepsOnly = ExerciseService.shared.getExercise(by: exerciseId, modelContext: modelContext)?.isRepsOnly ?? false
            let earlier = (try? modelContext.fetch(FetchDescriptor<WorkoutSet>(
                predicate: #Predicate<WorkoutSet> { $0.exerciseId == exerciseId && $0.isCompleted && $0.date < dayStart }
            ))) ?? []
            if Self.isNewRecord(todaySets: todaySets, earlierSets: earlier, isRepsOnly: isRepsOnly) {
                newRecords += 1
            }
        }

        // Week and month comparisons read from the start of last month (or last week, if earlier).
        let since = min(previousPeriodStart(.month, now: now, calendar: calendar),
                        previousPeriodStart(.weekOfYear, now: now, calendar: calendar))
        let recentSets = (try? modelContext.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate<WorkoutSet> { $0.isCompleted && $0.date >= since }
        ))) ?? []

        return WorkoutSummary(
            workoutName: workout.name,
            completedSets: setsByExercise.values.reduce(0) { $0 + $1.count },
            volumeKg: setsByExercise.values.reduce(0) { $0 + volumeKg($1) },
            previousRoutineVolumeKg: previousRoutineVolume(for: workout, modelContext: modelContext),
            newRecords: newRecords,
            week: periodToDateVolume(sets: recentSets, period: .weekOfYear, now: now, calendar: calendar),
            month: periodToDateVolume(sets: recentSets, period: .month, now: now, calendar: calendar)
        )
    }
}
