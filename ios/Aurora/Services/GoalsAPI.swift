import Foundation
import Supabase

/// The year's goal (in books, pages or hours) and the week ring's target. The database works
/// out how far along a goal is (`reader_goal`), so every screen and the stamps agree.
extension AuroraAPI {
    /// Someone's goal for a year with its progress: nil when they set none, or their reading
    /// is hidden from this reader.
    func readerGoal(userId: UUID, year: Int) async throws -> YearGoalProgress? {
        struct Params: Encodable { let p_user: UUID; let p_year: Int; let p_tz: String }
        struct Row: Decodable { let unit: String; let target: Int; let done: Int }
        do {
            let rows: [Row] = try await client
                .rpc("reader_goal", params: Params(p_user: userId, p_year: year, p_tz: TimeZone.current.identifier))
                .execute()
                .value
            guard let row = rows.first, let unit = GoalUnit(rawValue: row.unit) else { return nil }
            return YearGoalProgress(year: year, unit: unit, target: row.target, done: row.done)
        } catch let error as PostgrestError where error.code == "PGRST202" {
            // Before the own-goals migration is live: the books goal and the year's finishes,
            // read as they used to be.
            struct Goal: Decodable { let books: Int }
            let goals: [Goal] = try await client
                .from("reading_goals")
                .select("books")
                .eq("user_id", value: userId.uuidString)
                .eq("year", value: year)
                .limit(1)
                .execute()
                .value
            guard let books = goals.first?.books else { return nil }
            let finished = try await client
                .from("user_books")
                .select("id", head: true, count: .exact)
                .eq("user_id", value: userId.uuidString)
                .eq("status", value: "finished")
                .gte("finished_on", value: "\(year)-01-01")
                .lte("finished_on", value: "\(year)-12-31")
                .execute()
                .count
            return YearGoalProgress(year: year, unit: .books, target: books, done: finished ?? 0)
        }
    }

    /// The signed-in reader's goal for a year, as they set it.
    func yearlyGoal(year: Int) async throws -> YearGoalChoice? {
        let userId = try await currentUserId()
        return try await readerGoal(userId: userId, year: year).map { YearGoalChoice(unit: $0.unit, target: $0.target) }
    }

    /// Sets the reader's goal for a year, or removes it with nil. One goal a year: a new one
    /// replaces the old, whatever it counted.
    func setYearlyGoal(year: Int, goal: YearGoalChoice?) async throws {
        struct Params: Encodable {
            let p_year: Int
            let p_unit: String?
            let p_target: Int?

            // A removed goal must send p_target as null, not leave it out.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_year, forKey: .p_year)
                try c.encode(p_unit, forKey: .p_unit)
                try c.encode(p_target, forKey: .p_target)
            }

            enum CodingKeys: String, CodingKey { case p_year, p_unit, p_target }
        }
        let target = goal.map { min($0.unit.max, max(1, $0.target)) }
        do {
            try await client
                .rpc("set_reading_goal", params: Params(p_year: year, p_unit: goal?.unit.rawValue ?? GoalUnit.books.rawValue, p_target: target))
                .execute()
        } catch let error as PostgrestError where error.code == "PGRST202" && (goal == nil || goal?.unit == .books) {
            // Before the own-goals migration is live: the books goal, written as it used to be.
            let userId = try await currentUserId()
            if let target {
                struct Goal: Encodable {
                    let user_id: UUID
                    let year: Int
                    let books: Int
                }
                try await client
                    .from("reading_goals")
                    .upsert(Goal(user_id: userId, year: year, books: target), onConflict: "user_id,year")
                    .execute()
            } else {
                try await client
                    .from("reading_goals")
                    .delete()
                    .eq("user_id", value: userId.uuidString)
                    .eq("year", value: year)
                    .execute()
            }
        }
    }

    /// Reading days a week that close the week ring, 1 to 7.
    func setWeekDaysGoal(_ days: Int) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable { let user_id: UUID; let week_days_goal: Int }
        let value = min(WeekDaysGoal.range.upperBound, max(WeekDaysGoal.range.lowerBound, days))
        try await client
            .from("user_settings")
            .upsert(Row(user_id: userId, week_days_goal: value), onConflict: "user_id")
            .execute()
    }

    /// Sets or changes the day to finish a book by (YYYY-MM-DD). Only the reader ever sees it.
    func setFinishBy(shelfEntryId: UUID, day: String, remind: Bool) async throws {
        struct Row: Encodable { let user_book_id: UUID; let finish_by: String; let remind: Bool }
        try await client
            .from("finish_goals")
            .upsert(Row(user_book_id: shelfEntryId, finish_by: day, remind: remind), onConflict: "user_book_id")
            .execute()
    }

    func removeFinishBy(shelfEntryId: UUID) async throws {
        try await client
            .from("finish_goals")
            .delete()
            .eq("user_book_id", value: shelfEntryId.uuidString)
            .execute()
    }

    /// Sets or changes a goal to read the books on a shelf, all at once. No shelf makes a new one
    /// called `name`; no books leaves the shelf's as they are.
    func saveShelfGoal(shelfId: UUID?, name: String?, entryIds: [UUID]?, finishBy: String?) async throws {
        // Left out, each of these is null to the database, which is what nil means here.
        struct Params: Encodable { let p_shelf: UUID?; let p_name: String?; let p_books: [UUID]?; let p_finish_by: String? }
        try await client
            .rpc("save_shelf_goal", params: Params(p_shelf: shelfId, p_name: name, p_books: entryIds, p_finish_by: finishBy))
            .execute()
    }

    /// Takes the goal away. The shelf and its books stay.
    func removeShelfGoal(_ shelfId: UUID) async throws {
        try await client
            .from("shelf_goals")
            .delete()
            .eq("collection_id", value: shelfId.uuidString)
            .execute()
    }

    /// Sets or changes the goal to read a little more a day. There is one at a time, and only the
    /// reader ever sees it.
    func savePaceGoal(_ goal: PaceGoal) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable { let user_id: UUID; let unit: String; let from_amount: Int; let target: Int; let ends_on: String }
        try await client
            .from("pace_goals")
            .upsert(
                Row(user_id: userId, unit: goal.unit.rawValue, from_amount: goal.from, target: goal.target, ends_on: goal.endsOn),
                onConflict: "user_id"
            )
            .execute()
    }

    func removePaceGoal() async throws {
        let userId = try await currentUserId()
        try await client.from("pace_goals").delete().eq("user_id", value: userId.uuidString).execute()
    }
}
