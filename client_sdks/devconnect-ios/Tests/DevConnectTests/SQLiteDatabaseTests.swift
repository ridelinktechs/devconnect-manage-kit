@testable import DevConnect
import SQLite3
import XCTest

final class SQLiteDatabaseTests: XCTestCase {
    private var path = ""

    override func setUpWithError() throws {
        path = FileManager.default.temporaryDirectory.appendingPathComponent("dc-\(UUID().uuidString).sqlite").path
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        let sql = #"""
            CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT NOT NULL, score REAL, avatar BLOB);
            INSERT INTO users (name, score, avatar) VALUES ('Ann', 1.5, x'0102'), ('Bob', NULL, NULL);
            CREATE TABLE "odd ""name""" (v INTEGER);
            WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 1001)
            INSERT INTO "odd ""name""" SELECT i FROM n;
            """#
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        DevConnect.registerDatabase(name: "test.db", path: path)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: path)
    }

    func testSchemaListsTablesColumnsAndCounts() throws {
        let schema = SQLiteDatabase.schema((name: "test.db", path: path))
        XCTAssertEqual(schema["name"] as? String, "test.db")
        let tables = try XCTUnwrap(schema["tables"] as? [[String: Any]])
        XCTAssertEqual(tables.map { $0["name"] as? String }, ["odd \"name\"", "users"])
        XCTAssertEqual(tables[0]["rowCount"] as? Int64, 1001)
        let columns = try XCTUnwrap(tables[1]["columns"] as? [[String: Any]])
        XCTAssertEqual(columns.map { $0["name"] as? String }, ["id", "name", "score", "avatar"])
        XCTAssertEqual(columns[0]["isPrimaryKey"] as? Bool, true)
        XCTAssertEqual(columns[1]["isNullable"] as? Bool, false)
        XCTAssertEqual(columns[2]["type"] as? String, "REAL")
    }

    func testQueryReturnsTypedRows() throws {
        let result = SQLiteDatabase.query(database: "test.db", sql: "SELECT * FROM users ORDER BY id")
        XCTAssertNil(result["error"])
        XCTAssertEqual(result["columns"] as? [String], ["id", "name", "score", "avatar"])
        XCTAssertEqual(result["truncated"] as? Bool, false)
        XCTAssertNotNil(result["executionTimeMs"] as? Int)
        let rows = try XCTUnwrap(result["rows"] as? [[String: Any]])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0]["name"] as? String, "Ann")
        XCTAssertEqual(rows[0]["score"] as? Double, 1.5)
        XCTAssertEqual(rows[0]["avatar"] as? String, "<blob 2 bytes>")
        XCTAssertTrue(rows[1]["score"] is NSNull)
        XCTAssertNotNil(encodeJSON(jsonValue(result)), "the result is valid JSON")
    }

    func testQueriesStopAtAThousandRows() throws {
        let result = SQLiteDatabase.query(database: "test.db", sql: "SELECT v FROM \"odd \"\"name\"\"\"")
        XCTAssertEqual((result["rows"] as? [Any])?.count, 1000)
        XCTAssertEqual(result["truncated"] as? Bool, true)
    }

    func testErrors() {
        XCTAssertEqual(SQLiteDatabase.query(database: "nope", sql: "SELECT 1")["error"] as? String, "Unknown database: nope")
        let bad = SQLiteDatabase.query(database: "test.db", sql: "SELEKT")
        XCTAssertNotNil(bad["error"] as? String)
        XCTAssertEqual((bad["rows"] as? [Any])?.count, 0)
    }
}
