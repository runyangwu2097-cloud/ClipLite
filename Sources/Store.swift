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
 typealias Row=[String]
 @discardableResult func sql(_ query:String,_ args:[String]=[],_ visit:((Row)->Void)?=nil)throws->String{
    var stmt:OpaquePointer?
    guard sqlite3_prepare_v2(db,query,-1,&stmt,nil)==0 else{throw Failure.disk}
    defer{sqlite3_finalize(stmt)}
    for (i,v) in args.enumerated(){
        guard sqlite3_bind_text(stmt,Int32(i+1),v,Int32(v.utf8.count),unsafeBitCast(-1,to:sqlite3_destructor_type.self))==0 else{throw Failure.disk}
    }
    var first=""
    while true {
        switch sqlite3_step(stmt){
        case SQLITE_DONE:return first
        case SQLITE_ROW:
            let row=(0..<sqlite3_column_count(stmt)).map{ i ->String in
                guard let p=sqlite3_column_text(stmt,i) else{return ""}
                return String(decoding:UnsafeBufferPointer(start:p,count:Int(sqlite3_column_bytes(stmt,i))),as:UTF8.self)
            }
            first=row.first ?? "";visit?(row)
        default:throw Failure.disk
        }
    }
 }
 func record(_ data:Data,kind:String="text",now:Double=Date().timeIntervalSince1970)throws{
    let hash=kind+Data(SHA256.hash(data:data)).base64EncodedString()
    let body=String(decoding:data,as:UTF8.self)
    guard !body.isEmpty,data.count<=1048576 else{throw Failure.limit}
    let title=String(body.prefix(160)).components(separatedBy:.newlines).joined(separator:" ")
    try sql("INSERT INTO items(kind,hash,stamp,size,title,body) VALUES(?,?,?,?,?,?) ON CONFLICT(hash) DO UPDATE SET stamp=excluded.stamp",[kind,hash,String(now),String(data.count),title,body])
 }
 func page(_ q:String="",_ offset:Int=0)throws->[Entry]{
    var result=[Entry]()
    let pattern="%"+q.prefix(200).map{ ["%","_","!"].contains($0) ? "!"+String($0):String($0)}.joined(separator:"%")+"%"
    let filter=q.isEmpty ? "":" WHERE body LIKE ? ESCAPE '!' ORDER BY instr(lower(body),lower(?))=0,"
    try sql("SELECT id,kind,title,pin,stamp FROM items"+(q.isEmpty ? " ORDER BY":filter)+" pin DESC,stamp DESC,id DESC LIMIT 20 OFFSET ?",(q.isEmpty ? []:[pattern,q])+[String(offset)]){result.append(Entry($0))}
    return result
 }
}
import CryptoKit
struct Entry {
 let id,kind,title:String
 let pinned:Bool
 let time:Double
 init(_ row:[String]){id=row[0];kind=row[1];title=row[2];pinned=row[3]=="1";time=Double(row[4]) ?? 0}
}
