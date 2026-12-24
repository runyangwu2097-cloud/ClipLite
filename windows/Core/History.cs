using Microsoft.Data.Sqlite;
using System.Security.Cryptography;
using System.Text;

namespace ClipLite;

public record Entry(long Id, string Summary, bool Image, bool Pinned, long Stamp)
{
    public string Icon => Pinned ? "📌" : Image ? "▧" : "T";
    public string Time => DateTimeOffset.FromUnixTimeMilliseconds(Stamp).ToLocalTime()
        .ToString("MM-dd HH:mm");
}

public sealed class History : IDisposable
{
    public const int TextLimit = 1 << 20, ImageLimit = 20 << 20;
    readonly SqliteConnection db;
    readonly long budget;
    readonly TimeProvider clock;
    long Now => clock.GetUtcNow().ToUnixTimeMilliseconds();

    public History(string path, long budget = 200L << 20, TimeProvider? clock = null)
    {
        this.clock = clock ?? TimeProvider.System;
        this.budget = budget;
        db = new(new SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString());
        db.Open();
        db.CreateFunction<string, string, int>("score", Score);
        Run("""
            PRAGMA secure_delete=ON;
            CREATE TABLE IF NOT EXISTS clips(
              id INTEGER PRIMARY KEY AUTOINCREMENT, stamp INTEGER, pinned INTEGER DEFAULT 0,
              image INTEGER, digest BLOB, summary TEXT, body BLOB, UNIQUE(image,digest));
            """);
        Clean();
    }

    SqliteCommand Command(string sql, params object[] args)
    {
        var cmd = db.CreateCommand();
        cmd.Transaction = transaction;
        cmd.CommandText = sql;
        for (int i = 0; i < args.Length; i++) cmd.Parameters.AddWithValue("$" + i, args[i]);
        return cmd;
    }

    SqliteTransaction? transaction;
    void Run(string sql, params object[] args)
    {
        using var cmd = Command(sql, args);
        cmd.ExecuteNonQuery();
    }

    public bool AddText(string text) => text.Length <= TextLimit &&
        Add(Encoding.UTF8.GetBytes(text), false, text[..Math.Min(160, text.Length)].ReplaceLineEndings(" "));

    public bool AddImage(byte[] png, int width, int height) =>
        width > 0 && height > 0 && (long)width * height <= 33000000 &&
        Add(png, true, $"图片   {width} × {height}");

    bool Add(byte[] data, bool image, string summary)
    {
        if (data.Length == 0 || data.Length > (image ? ImageLimit : TextLimit)) return false;
        using var tx = db.BeginTransaction();
        transaction = tx;
        try
        {
            using var insert = Command("""
                INSERT INTO clips(stamp,image,digest,summary,body) VALUES($0,$1,$2,$3,$4)
                ON CONFLICT(image,digest) DO UPDATE SET stamp=excluded.stamp RETURNING id
                """, Now, image, SHA256.HashData(data), summary, data);
            long id = (long)insert.ExecuteScalar()!;
            Clean();
            using var check = Command("SELECT 1 FROM clips WHERE id=$0", id);
            if (check.ExecuteScalar() == null) return false;
            tx.Commit();
            return true;
        }
        finally { transaction = null; }
    }

    public void Clean()
    {
        Run("""
            DELETE FROM clips WHERE id IN (
              SELECT id FROM (
                SELECT id,image,stamp,row_number() OVER(PARTITION BY image ORDER BY stamp DESC,id DESC) n
                FROM clips WHERE pinned=0)
              WHERE n > iif(image,100,1000) OR stamp < $0-iif(image,3,30)*86400000);
            DELETE FROM clips WHERE id IN (
              SELECT id FROM (
                SELECT id,pinned,sum(length(body)) OVER(ORDER BY pinned DESC,stamp DESC,id DESC) total
                FROM clips)
              WHERE pinned=0 AND total>$1);
            """, Now, budget);
    }

    static int Score(string value, string query)
    {
        if (value.Contains(query, StringComparison.OrdinalIgnoreCase)) return 2;
        int pos = 0;
        foreach (char c in value)
            if (char.ToUpperInvariant(c) == char.ToUpperInvariant(query[pos]) && ++pos == query.Length)
                return 1;
        return 0;
    }

    public List<Entry> Search(string query)
    {
        using var cmd = Command("""
            SELECT id,summary,image,pinned,stamp,
              CASE WHEN $0='' THEN 2 ELSE score(iif(image,summary,cast(body AS TEXT)),$0) END AS rank
            FROM clips WHERE rank>0 ORDER BY rank DESC,pinned DESC,stamp DESC,id DESC
            """, query);
        using var r = cmd.ExecuteReader();
        List<Entry> rows = [];
        while (r.Read()) rows.Add(new(r.GetInt64(0), r.GetString(1), r.GetBoolean(2), r.GetBoolean(3), r.GetInt64(4)));
        return rows;
    }

    public byte[]? Read(long id)
    {
        using var cmd = Command("SELECT body FROM clips WHERE id=$0", id);
        return cmd.ExecuteScalar() as byte[];
    }

    public void Pin(long id) => Run("UPDATE clips SET pinned=1-pinned WHERE id=$0", id);
    public void Delete(long id) => Run("DELETE FROM clips WHERE id=$0", id);
    public void Clear(bool all) => Run("DELETE FROM clips WHERE $0 OR pinned=0", all);
    public void Dispose() => db.Dispose();
}
