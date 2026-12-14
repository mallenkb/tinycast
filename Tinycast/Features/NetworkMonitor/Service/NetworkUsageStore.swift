import Foundation
import SQLite3

struct NetworkUsageStore: Sendable {
    typealias Days = [NetworkDay: NetworkTraffic]
    let url: URL
    private enum Failure: Error { case database }

    @concurrent func read() async throws -> Days {
        try access { db in
            var statement: OpaquePointer?
            guard
                sqlite3_prepare_v2(db, "SELECT day, received, sent FROM usage", -1, &statement, nil)
                    == SQLITE_OK
            else { throw Failure.database }
            defer { sqlite3_finalize(statement) }
            var days = Days()
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    days[NetworkDay(key: Int(sqlite3_column_int(statement, 0)))] = NetworkTraffic(
                        received: sqlite3_column_int64(statement, 1), sent: sqlite3_column_int64(statement, 2)
                    )
                case SQLITE_DONE: return days
                default: throw Failure.database
                }
            }
        }
    }

    @concurrent func write(_ days: Days) async throws {
        try access { db in
            try execute("BEGIN IMMEDIATE", db)
            var statement: OpaquePointer?
            guard
                sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO usage VALUES (?, ?, ?)", -1, &statement, nil)
                    == SQLITE_OK
            else { throw Failure.database }
            defer { sqlite3_finalize(statement) }
            for (day, traffic) in days {
                sqlite3_bind_int64(statement, 1, Int64(day.key))
                sqlite3_bind_int64(statement, 2, traffic.received)
                sqlite3_bind_int64(statement, 3, traffic.sent)
                guard sqlite3_step(statement) == SQLITE_DONE else { throw Failure.database }
                sqlite3_reset(statement)
            }
            try execute("COMMIT", db)
        }
    }

    private func access<T>(_ operation: (OpaquePointer) throws -> T) throws -> T {
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open(url.path, &handle) == SQLITE_OK, let db = handle else { throw Failure.database }
        try execute(
            "CREATE TABLE IF NOT EXISTS usage(day INTEGER PRIMARY KEY, received INTEGER, sent INTEGER)", db)
        return try operation(db)
    }

    private func execute(_ sql: String, _ db: OpaquePointer) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Failure.database }
    }
}
