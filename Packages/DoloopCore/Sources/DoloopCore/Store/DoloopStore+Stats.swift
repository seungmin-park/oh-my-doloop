import Foundation
import GRDB

/// 비행과 습관 통계. 기록에서 계산하고 저장하지 않는다.
extension DoloopStore {
    public func flightStats(in period: StatPeriod) throws -> FlightStats {
        FlightStats(log: try flightLog(), period: period, today: today(), now: clock(), timeZone: timeZone())
    }

    /// `day`가 든 달의 습관별 통계. 지운 습관은 한 번이라도 기록했고 그달에 표시가 있는 것만 나온다.
    public func routineMonths(in day: LogicalDay) throws -> [RoutineMonth] {
        let today = today()
        let month = StatPeriod(.month, containing: day).range(first: nil, today: today)
        return try dbQueue.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT * FROM routine WHERE \(Self.routineComplete) AND start_day <= ?", arguments: [month.upperBound.description])
            return try rows.compactMap { row -> (createdAt: Date, month: RoutineMonth)? in
                let routine = try Self.decodeRoutine(row)
                let deletedAt: Int64? = row["deleted_at"]
                let isActive = deletedAt == nil && (routine.finishDay.map { $0 >= month.lowerBound } ?? true)
                let last = min(month.upperBound, today, routine.finishDay ?? today)
                guard isActive || last >= month.lowerBound else { return nil }
                let (history, versions, records) = try Self.history(db, of: routine, today: today)
                let marks = history.marks.filter { month.contains($0.key) }
                guard isActive || (!marks.isEmpty && records.values.contains { $0.status != .empty || $0.count > 0 }) else { return nil }
                let recorded = month.contains(today) ? nil : records.values.filter { month.contains($0.day) && $0.status != .empty }.max { $0.day < $1.day }?.version
                guard let version = recorded ?? versions.last(where: { $0.validAfter < last }) ?? versions.first else { return nil }
                return (routine.createdAt, RoutineMonth(
                    routineID: routine.id,
                    version: version,
                    marks: marks,
                    currentStreak: deletedAt == nil && (routine.finishDay.map { $0 >= today } ?? true) ? history.streak.count : 0,
                    missedCount: history.missedDays.count { month.contains($0) },
                    milestones: history.milestones.filter { month.contains($0.day) }
                ))
            }
            .sorted {
                ($0.month.version.schedule.sortPosition, $0.createdAt, $0.month.id) < ($1.month.version.schedule.sortPosition, $1.createdAt, $1.month.id)
            }
            .map(\.month)
        }
    }
}
