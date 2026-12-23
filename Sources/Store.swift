import Foundation
import SQLite3
enum Failure:Error {case disk, limit, invalid}
final class Store {
 var db:OpaquePointer?
 func open() throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    guard sqlite3_open(root.appendingPathComponent("history.sqlite").path,&db)==0 else{throw Failure.disk}
    sqlite3_busy_timeout(db,1500)
    guard sqlite3_exec(db,"PRAGMA cache_size=-2048; PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS items(id INTEGER PRIMARY KEY AUTOINCREMENT,kind TEXT,hash TEXT UNIQUE,stamp REAL,pin INTEGER DEFAULT 0,size INTEGER,title TEXT,body TEXT)",nil,nil,nil)==0 else{throw Failure.disk}
 }
}
