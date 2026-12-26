import CryptoKit
import Foundation
import SQLite3

enum Failure: Error { case disk, limit, invalid }
enum HistoryFilter: Int, CaseIterable {
  case all, pinned, text, images, links

  var predicate: String {
    switch self {
    case .all: return "1"
    case .pinned: return "pin=1"
    case .text: return "kind='text'"
    case .images: return "kind!='text'"
    case .links: return "kind='text' AND (title LIKE 'http://%' OR title LIKE 'https://%')"
    }
  }
}

final class Store {
  private let decoder = Decoder()
  var db: OpaquePointer?
  func open() throws {
    try FileManager.default.createDirectory(
      at: root,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    guard sqlite3_open(root.appendingPathComponent("history.sqlite").path, &db) == 0
    else { throw Failure.disk }
    sqlite3_busy_timeout(db, 1500)
    guard
      sqlite3_exec(
        db,
        "PRAGMA cache_size=-2048; PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS items(id INTEGER PRIMARY KEY AUTOINCREMENT,kind TEXT,hash TEXT UNIQUE,stamp REAL,pin INTEGER DEFAULT 0,size INTEGER,title TEXT,body TEXT)",
        nil,
        nil,
        nil
      ) == 0
    else { throw Failure.disk }
    try sql("CREATE INDEX IF NOT EXISTS recent ON items(pin DESC,stamp DESC,id DESC)")
    try sql("CREATE TEMP TABLE garbage(id INTEGER)")
    try sql(
      "CREATE TEMP TRIGGER discard AFTER DELETE ON items WHEN old.kind!='text' BEGIN INSERT INTO garbage VALUES(old.id); END"
    )
    try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    try recover()
    try clean()
  }

  typealias Row = [String]
  @discardableResult func sql(
    _ query: String, _ args: [String] = [],
    _ visit: ((Row) -> Void)? = nil
  ) throws -> String {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == 0 else { throw Failure.disk }
    defer { sqlite3_finalize(stmt) }
    for (i, v) in args.enumerated() {
      guard
        sqlite3_bind_text(
          stmt,
          Int32(i + 1),
          v,
          Int32(v.utf8.count),
          unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        ) == 0
      else { throw Failure.disk }
    }
    var first = ""
    while true {
      switch sqlite3_step(stmt) {
      case SQLITE_DONE: return first
      case SQLITE_ROW:
        let row = (0..<sqlite3_column_count(stmt)).map { i -> String in
          guard let p = sqlite3_column_text(stmt, i) else { return "" }
          return String(
            decoding: UnsafeBufferPointer(start: p, count: Int(sqlite3_column_bytes(stmt, i))),
            as: UTF8.self
          )
        }
        first = row.first ?? ""
        visit?(row)
      default: throw Failure.disk
      }
    }
  }

  func record(_ data: Data, kind: String = "text", now: Double = Date().timeIntervalSince1970)
    throws
  {
    guard !data.isEmpty, data.count <= (kind == "text" ? 1 : 20) * 1_048_576 else {
      throw Failure.limit
    }
    let hash = digest(data, kind)
    if try !sql("SELECT id FROM items WHERE hash=?", [hash]).isEmpty {
      try sql("UPDATE items SET stamp=? WHERE hash=?", [String(now), hash])
      try clean(now)
      return
    }
    let body = kind == "text" ? String(decoding: data, as: UTF8.self) : ""
    let preview = kind == "text" ? nil : try decoder.make(data)
    let size = data.count + (preview?.1.count ?? 0)
    let title =
      preview?.0
      ?? String(body.prefix(160)).components(separatedBy: .newlines)
      .joined(separator: " ")
    let fixed = try Int(sql("SELECT coalesce(sum(size),0) FROM items WHERE pin=1")) ?? 0
    guard fixed + size <= limits[4] * 1_048_576 else { throw Failure.limit }
    try sql("BEGIN IMMEDIATE")
    var created = [URL]()
    do {
      try sql(
        "INSERT INTO items(kind,hash,stamp,size,title,body) VALUES(?,?,?,?,?,?)",
        [kind, hash, String(now), String(size), title, body]
      )
      if let preview {
        let id = String(sqlite3_last_insert_rowid(db))
        for (path, bytes) in [(file(id), data), (file(id, true), preview.1)] {
          try bytes.write(to: path, options: .atomic)
          created.append(path)
        }
      }
      try trim(now)
      try sql("COMMIT")
    } catch {
      _ = try? sql("ROLLBACK")
      for path in created { try? FileManager.default.removeItem(at: path) }
      throw error
    }
    try collect()
  }

  var limits =
    isolated ? defaults : (UserDefaults.standard.array(forKey: "limits") as? [Int] ?? defaults)
  func trim(_ now: Double) throws {
    for i in 0...1 {
      let whereSQL = "pin=0 AND kind" + (i == 0 ? "=" : "!=") + "'text'"
      try sql(
        "DELETE FROM items WHERE " + whereSQL + " AND stamp<=?",
        [String(now - Double(limits[i + 2]) * 86400)]
      )
      try sql(
        "DELETE FROM items WHERE id IN (SELECT id FROM items WHERE " + whereSQL
          + " ORDER BY stamp DESC,id DESC LIMIT -1 OFFSET ?)",
        [String(limits[i])]
      )
    }
    var excess =
      try (Int(sql("SELECT coalesce(sum(size),0) FROM items")) ?? 0) - limits[4] * 1_048_576
    while excess > 0 {
      let size =
        try sql(
          "DELETE FROM items WHERE id=(SELECT id FROM items WHERE pin=0 ORDER BY stamp,id LIMIT 1) RETURNING size"
        )
      guard let bytes = Int(size) else { break }
      excess -= bytes
    }
  }

  func releaseMemory() {
    decoder.stop()
    sqlite3_db_release_memory(db)
    // Wait for the closing window and pending main-queue image callbacks to drain.
    worker.asyncAfter(deadline: .now() + 1) {
      malloc_zone_pressure_relief(nil, 0)
    }
  }

  func clean(_ now: Double = Date().timeIntervalSince1970) throws {
    try trim(now)
    try collect()
    sqlite3_db_release_memory(db)
  }

  func collect() throws {
    var failed = false
    try sql("SELECT id FROM garbage") { row in
      for path in [file(row[0]), file(row[0], true)]
      where FileManager.default.fileExists(atPath: path.path) {
        do { try FileManager.default.removeItem(at: path) } catch { failed = true }
      }
    }
    if failed { throw Failure.disk }
    try sql("DELETE FROM garbage")
  }

  var missing = false
  func recover() throws {
    let fm = FileManager.default
    guard
      let files = fm.enumerator(
        at: images, includingPropertiesForKeys: nil, options: [.skipsSubdirectoryDescendants])
    else { throw Failure.disk }
    for case let url as URL in files {
      let name = url.lastPathComponent
      let id = String(name.prefix(while: { $0.isNumber }))
      if try (name != id + ".thumb" && name != id + ".original")
        || sql("SELECT id FROM items WHERE id=? AND kind!='text'", [id])
          .isEmpty
      {
        try fm.removeItem(at: images.appendingPathComponent(name))
      }
    }
    try sql("SELECT id FROM items WHERE kind!='text'") { row in
      if !fm.fileExists(atPath: file(row[0]).path) { self.missing = true }
    }
  }

  func payload(_ item: Entry) throws -> Data {
    if item.kind == "text" {
      return try Data(sql("SELECT body FROM items WHERE id=?", [item.id]).utf8)
    }
    guard let size = try file(item.id).resourceValues(forKeys: [.fileSizeKey]).fileSize,
      size <= 20_971_520
    else { throw Failure.invalid }
    let bytes = try Data(contentsOf: file(item.id), options: .mappedIfSafe)
    guard try digest(bytes, item.kind) == sql("SELECT hash FROM items WHERE id=?", [item.id])
    else { throw Failure.invalid }
    return bytes
  }

  // Only interrupt the active SELECT. A cancelled search must never abort a later write.
  static let pageSize = 20
  func page(
    _ q: String = "", _ offset: Int = 0, lookAhead: Bool = false,
    category: HistoryFilter = .all, cancellation: Progress = Progress(totalUnitCount: 1)
  ) throws -> [Entry] {
    sqlite3_progress_handler(
      db, 300,
      { raw in
        guard let raw else { return 0 }
        return Unmanaged<Progress>.fromOpaque(raw).takeUnretainedValue().isCancelled ? 1 : 0
      }, Unmanaged.passUnretained(cancellation).toOpaque())
    defer {
      sqlite3_progress_handler(db, 0, nil, nil)
      withExtendedLifetime(cancellation) {}
    }
    var result = [Entry]()
    let pattern =
      "%"
      + q.map { ["%", "_", "!"].contains($0) ? "!" + String($0) : String($0) }
      .joined(separator: "%") + "%"
    let filter =
      q.isEmpty ? " ORDER BY" : " AND body LIKE ? ESCAPE '!' ORDER BY instr(lower(body),lower(?))=0,"
    try sql(
      "SELECT id,kind,title,pin,stamp FROM items WHERE " + category.predicate + filter
        + " pin DESC,stamp DESC,id DESC LIMIT ? OFFSET ?",
      (q.isEmpty ? [] : [pattern, q]) + [String(Self.pageSize + (lookAhead ? 1 : 0)), String(offset)]
    ) { result.append(Entry($0)) }
    return result
  }
}

struct Entry {
  let id, kind, title: String
  let pinned: Bool
  let time: Double
  init(_ row: [String]) {
    id = row[0]
    kind = row[1]
    title = row[2]
    pinned = row[3] == "1"
    time = Double(row[4]) ?? 0
  }
}

let defaults = [1000, 100, 30, 3, 200]
