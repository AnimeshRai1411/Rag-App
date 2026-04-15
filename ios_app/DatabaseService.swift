import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
class DatabaseService {
    static let shared = DatabaseService()
    private var db: OpaquePointer?

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dbPath = docs.appendingPathComponent("vectorstore.db").path
        if sqlite3_open(dbPath, &db) == SQLITE_OK {
            print("[DB] Opened at: \(dbPath)")
            clearAll() // clears old chunks
            createTable()
        }
    }
    private func createTable() {
        let sql = """
            CREATE TABLE IF NOT EXISTS chunks (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                text TEXT NOT NULL,
                source TEXT NOT NULL,
                embedding BLOB NOT NULL
            );
        """
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    func addChunk(text: String, source: String, embedding: [Float]) {
        let sql = "INSERT INTO chunks (text, source, embedding) VALUES (?, ?, ?);"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, text, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, source, -1, SQLITE_TRANSIENT)
            embedding.withUnsafeBytes { ptr in
                sqlite3_bind_blob(stmt, 3, ptr.baseAddress, Int32(embedding.count * 4), SQLITE_TRANSIENT)
            }
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
    }

    func search(queryEmbedding: [Float], topK: Int = 3) -> [(text: String, source: String, score: Float)] {
        var results: [(text: String, source: String, embedding: [Float])] = []
        let sql = "SELECT text, source, embedding FROM chunks;"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let text = String(cString: sqlite3_column_text(stmt, 0))
                let source = String(cString: sqlite3_column_text(stmt, 1))
                let blobSize = sqlite3_column_bytes(stmt, 2)
                let blobPtr = sqlite3_column_blob(stmt, 2)
                let count = Int(blobSize) / 4
                var embedding = [Float](repeating: 0, count: count)
                if let ptr = blobPtr {
                    embedding.withUnsafeMutableBytes { dest in
                        dest.baseAddress?.copyMemory(from: ptr, byteCount: Int(blobSize))
                    }
                }
                results.append((text: text, source: source, embedding: embedding))
            }
        }
        sqlite3_finalize(stmt)

        let scored = results.map { chunk -> (text: String, source: String, score: Float) in
            let score = cosineSimilarity(queryEmbedding, chunk.embedding)
            return (text: chunk.text, source: chunk.source, score: score)
        }
        return Array(scored.sorted { $0.score > $1.score }.prefix(topK))
    }

    func isEmpty() -> Bool {
        let sql = "SELECT COUNT(*) FROM chunks;"
        var stmt: OpaquePointer?
        var count: Int32 = 0
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            if sqlite3_step(stmt) == SQLITE_ROW {
                count = sqlite3_column_int(stmt, 0)
            }
        }
        sqlite3_finalize(stmt)
        return count == 0
    }

    func count() -> Int {
        let sql = "SELECT COUNT(*) FROM chunks;"
        var stmt: OpaquePointer?
        var count: Int32 = 0
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            if sqlite3_step(stmt) == SQLITE_ROW {
                count = sqlite3_column_int(stmt, 0)
            }
        }
        sqlite3_finalize(stmt)
        return Int(count)
    }

    func clearAll() {
        sqlite3_exec(db, "DELETE FROM chunks;", nil, nil, nil)
    }

    private func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0
        var normA: Float = 0
        var normB: Float = 0
        for i in 0..<a.count {
            dot += a[i] * b[i]
            normA += a[i] * a[i]
            normB += b[i] * b[i]
        }
        let denom = sqrt(normA) * sqrt(normB)
        return denom > 0 ? dot / denom : 0
    }
}
