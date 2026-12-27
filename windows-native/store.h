#pragma once
// Windows ships the SQLite ABI in winsqlite3.dll. Only import the calls we use.
using Id = long long;
using Str = std::wstring;
using Bytes = std::vector<unsigned char>;
struct sqlite3;
struct stmt;
extern "C" {
int sqlite3_open16(const void *, sqlite3 **);
int sqlite3_close(sqlite3 *);
int sqlite3_busy_timeout(sqlite3 *, int);
int sqlite3_exec(sqlite3 *, const char *, void *, void *, void *);
int sqlite3_prepare16_v2(sqlite3 *, const void *, int, stmt **, const void **);
int sqlite3_step(stmt *);
int sqlite3_finalize(stmt *);
int sqlite3_bind_int64(stmt *, int, Id);
int sqlite3_bind_blob(stmt *, int, const void *, int, void *);
int sqlite3_bind_text16(stmt *, int, const void *, int, void *);
Id sqlite3_column_int64(stmt *, int);
const void *sqlite3_column_text16(stmt *, int);
const void *sqlite3_column_blob(stmt *, int);
int sqlite3_column_bytes(stmt *, int);
}
struct Limits {
    int count[2]{1000, 100}, days[2]{30, 3}, mb = 200;
};
struct Row {
    Id id, stamp;
    bool image, pin;
    Str summary;
};
inline bool link(const Str &s) {
    return !_wcsnicmp(s.c_str(), L"http://", 7) || !_wcsnicmp(s.c_str(), L"https://", 8);
}
inline Id now() {
    FILETIME t;
    GetSystemTimeAsFileTime(&t);
    ULARGE_INTEGER v;
    v.LowPart = t.dwLowDateTime;
    v.HighPart = t.dwHighDateTime;
    return v.QuadPart / 10000;
}
inline Str lower(Str s) {
    if (!s.empty())
        CharLowerBuffW(s.data(), s.size());
    return s;
}
inline int rankText(Str s, const Str &q) {
    if (q.empty())
        return 2;
    s = lower(std::move(s));
    if (s.find(q) != Str::npos)
        return 2;
    size_t i = 0;
    for (auto c : s)
        if (c == q[i] && ++i == q.size())
            return 1;
    return 0;
}
struct Store {
    sqlite3 *db = nullptr;
    Limits limits;
    struct Query {
        stmt *p = nullptr;
        Query(Store &db, const wchar_t *sql) {
            if (sqlite3_prepare16_v2(db.db, sql, -1, &p, nullptr))
                throw 1;
        }
        Query(const Query &) = delete;
        ~Query() { sqlite3_finalize(p); }
        void bind(int i, Id n) {
            if (sqlite3_bind_int64(p, i, n))
                throw 1;
        }
        void text(int i, const Str &s) {
            if (sqlite3_bind_text16(p, i, s.data(), s.size() * 2, (void *)-1))
                throw 1;
        }
        void blob(int i, const void *b, int n) {
            if (sqlite3_bind_blob(p, i, b, n, (void *)-1))
                throw 1;
        }
        bool step() {
            int code = sqlite3_step(p);
            if (code != 100 && code != 101)
                throw code;
            return code == 100;
        }
        Id num(int i) { return sqlite3_column_int64(p, i); }
        Str str(int i) {
            auto s = (const wchar_t *)sqlite3_column_text16(p, i);
            return s ? s : L"";
        }
    };
    void exec(const char *sql) {
        if (sqlite3_exec(db, sql, nullptr, nullptr, nullptr))
            throw 1;
    }
    void open(const Str &path) {
        if (sqlite3_open16(path.c_str(), &db))
            throw 1;
        sqlite3_busy_timeout(db, 500);
        exec("PRAGMA secure_delete=ON;PRAGMA cache_size=-768;PRAGMA temp_store=MEMORY;"
             "CREATE TABLE IF NOT EXISTS items(id INTEGER PRIMARY KEY AUTOINCREMENT,stamp INTEGER,pin "
             "INTEGER DEFAULT 0,image INTEGER,hash BLOB,summary TEXT,body,UNIQUE(image,hash));"
             "CREATE INDEX IF NOT EXISTS recent ON items(pin DESC,stamp DESC,id DESC);");
        clean();
    }
    void close() {
        if (db) {
            sqlite3_close(db);
            db = nullptr;
        }
    }
    ~Store() { close(); }
    void clean(Id time = now()) {
        Query q(*this, LR"(DELETE FROM items WHERE id IN (SELECT id FROM (
      SELECT id,image,stamp,row_number() OVER(PARTITION BY image ORDER BY stamp DESC,id DESC) n FROM items WHERE pin=0)
      WHERE n>CASE image WHEN 1 THEN ?1 ELSE ?2 END OR stamp<CASE image WHEN 1 THEN ?3 ELSE ?4 END))");
        q.bind(1, limits.count[1]);
        q.bind(2, limits.count[0]);
        q.bind(3, time - limits.days[1] * 86400000LL);
        q.bind(4, time - limits.days[0] * 86400000LL);
        q.step();
        Query b(*this, LR"(DELETE FROM items WHERE id IN (SELECT id FROM (
      SELECT id,pin,sum(length(CAST(body AS BLOB))) OVER(ORDER BY pin DESC,stamp DESC,id DESC) total FROM items)
      WHERE pin=0 AND total>?1))");
        b.bind(1, Id(limits.mb) << 20);
        b.step();
    }
    bool add(const Str &text, const Bytes &png = {}, int width = 0, int height = 0, Id stamp = now()) {
        bool img = !png.empty();
        if (img ? (png.size() > 20 * 1024 * 1024 || width <= 0 || height <= 0 ||
                   Id(width) * height > 33000000)
                : (text.empty() || text.size() > 1048576 ||
                   WideCharToMultiByte(CP_UTF8, 0, text.c_str(), text.size(), nullptr, 0, nullptr, nullptr) >
                       1048576))
            return false;
        Str summary = img ? std::to_wstring(width) + L" × " + std::to_wstring(height) : text.substr(0, 160);
        for (auto &c : summary)
            if (c < 32)
                c = L' ';
        unsigned char hash[32];
        if (BCryptHash(BCRYPT_SHA256_ALG_HANDLE, nullptr, 0, img ? (PUCHAR)png.data() : (PUCHAR)text.data(),
                       img ? png.size() : text.size() * 2, hash, 32) < 0)
            throw 1;
        exec("BEGIN IMMEDIATE");
        try {
            {
                Query q(*this, L"INSERT INTO items(stamp,image,hash,summary,body) VALUES(?,?,?,?,?) ON "
                               L"CONFLICT(image,hash) DO UPDATE SET stamp=excluded.stamp");
                q.bind(1, stamp);
                q.bind(2, img);
                q.blob(3, hash, 32);
                q.text(4, summary);
                if (img)
                    q.blob(5, png.data(), png.size());
                else
                    q.text(5, text);
                q.step();
            }
            clean();
            bool ok;
            {
                Query q(*this, L"SELECT id FROM items WHERE image=? AND hash=?");
                q.bind(1, img);
                q.blob(2, hash, 32);
                ok = q.step();
            }
            exec(ok ? "COMMIT" : "ROLLBACK");
            return ok;
        } catch (...) {
            exec("ROLLBACK");
            throw;
        }
    }
    std::vector<Row> find(Str term = L"", int filter = 0, int page = 0) {
        term = lower(term);
        std::vector<Row> exact, weak;
        Query q(*this, LR"(SELECT id,stamp,image,pin,summary,CASE WHEN ?1 AND image=0 THEN body END FROM items
    WHERE (?2=0 OR (?2=1 AND pin) OR (?2=2 AND image=0) OR (?2=3 AND image=1)
    OR (?2=4 AND image=0 AND (summary LIKE 'http://%' OR summary LIKE 'https://%')))
    ORDER BY pin DESC,stamp DESC,id DESC)");
        q.bind(1, !term.empty());
        q.bind(2, filter);
        size_t skip = page * 20;
        while (q.step()) {
            Row item{q.num(0), q.num(1), bool(q.num(2)), bool(q.num(3)), q.str(4)};
            int score = term.empty() ? 2 : rankText(item.image ? item.summary : q.str(5), term);
            if (score == 2)
                exact.push_back(std::move(item));
            if (score == 1 && weak.size() < skip + 21)
                weak.push_back(std::move(item));
            if (exact.size() >= skip + 21)
                break;
        }
        exact.insert(exact.end(), weak.begin(), weak.end());
        if (exact.size() <= skip)
            return {};
        return {exact.begin() + skip, exact.begin() + std::min(skip + 21, exact.size())};
    }
    void change(Id id, bool pin) {
        Query q(*this, pin ? L"UPDATE items SET pin=1-pin WHERE id=?" : L"DELETE FROM items WHERE id=?");
        q.bind(1, id);
        q.step();
    }
    int count(bool all) {
        Query q(*this, all ? L"SELECT count(*) FROM items" : L"SELECT count(*) FROM items WHERE pin=0");
        q.step();
        return q.num(0);
    }
    void clear(bool all) { exec(all ? "DELETE FROM items" : "DELETE FROM items WHERE pin=0"); }
    Str read(Id id) {
        Query q(*this, L"SELECT body FROM items WHERE image=0 AND id=?");
        q.bind(1, id);
        return q.step() ? q.str(0) : Str();
    }
    Bytes picture(Id id) {
        Query q(*this, L"SELECT body FROM items WHERE image=1 AND id=?");
        q.bind(1, id);
        if (!q.step())
            return {};
        auto p = (const unsigned char *)sqlite3_column_blob(q.p, 0);
        return {p, p + sqlite3_column_bytes(q.p, 0)};
    }
};
