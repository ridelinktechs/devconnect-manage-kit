import Foundation
import SQLite3

/// The desktop's Database page on the SQLite files the app registered: their
/// tables (`client:database:schema`) and SQL queries (`client:database:query_result`).
enum SQLiteDatabase {
    static let maxRows = 1000

    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    /// `{name, tables: [{name, columns: [{name, type, isPrimaryKey, isNullable}], rowCount}]}`;
    /// an unreadable database is listed without tables.
    static func schema(_ database: (name: String, path: String)) -> [String: Any] {
        var tables: [[String: Any]] = []
        do {
            let names = try run(database.path, "SELECT name FROM sqlite_master WHERE type = 'table' "
                + "AND name NOT LIKE 'sqlite_%' ORDER BY name").rows.compactMap { $0["name"] as? String }
            for table in names {
                let quoted = "\"" + table.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                let columns = try run(database.path, "PRAGMA table_info(\(quoted))").rows.map { column -> [String: Any] in
                    [
                        "name": column["name"] as? String ?? "",
                        "type": column["type"] as? String ?? "",
                        "isPrimaryKey": (column["pk"] as? Int64 ?? 0) > 0,
                        "isNullable": (column["notnull"] as? Int64 ?? 0) == 0,
                    ]
                }
                let count = try run(database.path, "SELECT COUNT(*) AS c FROM \(quoted)").rows.first?["c"] as? Int64 ?? 0
                tables.append(["name": table, "columns": columns, "rowCount": count])
            }
        } catch {
            tables = []
        }
        return ["name": database.name, "tables": tables]
    }

    /// `{database, columns, rows, truncated, error?, executionTimeMs}`; an
    /// unknown database name is an error.
    static func query(database: String, sql: String) -> [String: Any] {
        let start = Date()
        var result: [String: Any] = ["database": database]
        do {
            guard let path = Registry.databaseList().first(where: { $0.name == database })?.path else {
                throw Failure(description: "Unknown database: \(database)")
            }
            let rows = try run(path, sql)
            result["columns"] = rows.columns
            result["rows"] = rows.rows
            result["truncated"] = rows.truncated
        } catch {
            result["columns"] = [String]()
            result["rows"] = [[String: Any]]()
            result["error"] = "\(error)"
        }
        result["executionTimeMs"] = Int((Date().timeIntervalSince(start) * 1000).rounded())
        return result
    }

    /// Runs the first statement of [sql] on the database at [path]; at most
    /// [maxRows] rows come back, `truncated` when there were more.
    static func run(_ path: String, _ sql: String) throws -> (columns: [String], rows: [[String: Any]], truncated: Bool) {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            throw Failure(description: db.map { String(cString: sqlite3_errmsg($0)) } ?? "Can't open \(path)")
        }
        sqlite3_busy_timeout(db, 2000)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw Failure(description: String(cString: sqlite3_errmsg(db)))
        }
        guard let statement else { return ([], [], false) } // only whitespace or a comment
        let count = sqlite3_column_count(statement)
        let columns = (0..<count).map { String(cString: sqlite3_column_name(statement, $0)) }
        var rows: [[String: Any]] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { return (columns, rows, false) }
            guard step == SQLITE_ROW else { throw Failure(description: String(cString: sqlite3_errmsg(db))) }
            if rows.count == maxRows { return (columns, rows, true) }
            var row: [String: Any] = [:]
            for i in 0..<count { row[columns[Int(i)]] = value(statement, i) }
            rows.append(row)
        }
    }

    private static func value(_ statement: OpaquePointer, _ column: Int32) -> Any {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_INTEGER: return sqlite3_column_int64(statement, column)
        case SQLITE_FLOAT: return sqlite3_column_double(statement, column)
        case SQLITE_TEXT: return String(cString: sqlite3_column_text(statement, column))
        case SQLITE_BLOB: return "<blob \(sqlite3_column_bytes(statement, column)) bytes>"
        default: return NSNull()
        }
    }
}
