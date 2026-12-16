"""核对数据库 v1 结构、文档和离线图。仅在内存建库。"""
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import unittest

ROOT = Path(__file__).resolve().parent
SQL = (ROOT/"schema-v1.sql").read_text(encoding="utf8")
DIGEST = "636bdd6029c771d7de8a3aa9123d1ce4849e753db4fe8460f8dcf9dc5448b7ba"


class SchemaV1(unittest.TestCase):
    def test_contract(self):
        self.assertEqual(hashlib.sha256(SQL.encode()).hexdigest(), DIGEST)
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.executescript(SQL)
        self.assertEqual(db.execute("PRAGMA user_version").fetchone(),(1,))
        stats = dict(db.execute("""SELECT type,count(*) FROM sqlite_schema
            WHERE name NOT LIKE 'sqlite_%' GROUP BY type"""))
        self.assertEqual(stats,dict(index=47,table=48,trigger=48,view=1))
        html = (ROOT/"数据库关系图.html").read_text(encoding="utf8")
        graph, _ = json.JSONDecoder().raw_decode(html.split("const data=",1)[1])
        names = {x["id"]:x["name"] for x in graph}
        self.assertEqual(len(names),48)
        relations = (ROOT/"数据库关系设计.md").read_text(encoding="utf8")
        fields = (ROOT/"数据表与字段.md").read_text(encoding="utf8")
        self.assertEqual(set(names.items()),{(k,n) for n,k in re.findall(
            r"^\| (\S+) \| ([a-z_]+) \|",relations,re.M)})
        count = links = 0
        for row in graph:
            table = row["id"]
            with self.subTest(table=table):
                body = fields.split(" · `"+table+"`\n")[1].split("\n##")[0]
                cols = re.findall(r"^\| `(\w+)` \| (INTEGER|TEXT)( 可空)? \|",body,re.M)
                actual = db.execute(f'PRAGMA table_info("{table}")').fetchall()
                self.assertEqual([v[1] for v in actual[:4]], ["id","created_at","updated_at","row_version"])
                self.assertEqual([(v[1],v[2],not v[3]) for v in actual[4:]],
                                 [(k,t,bool(opt)) for k,t,opt in cols])
                fk = {(v[3],v[2]) for v in db.execute(f'PRAGMA foreign_key_list("{table}")')}
                self.assertEqual(fk,set(re.findall(r"^\| `(\w+)` .*?→ `(\w+)\.id",body,re.M)))
                self.assertEqual(len(fk),len(row["r"]))
                for edge in row["r"]:
                    rel = ("|o" if edge["mode"]=="?" else "||")+".."+("o|" if edge["mode"]=="!" else "o{")
                    self.assertEqual(relations.count(f'{names[edge["p"]]} {rel} {row["name"]} : "{edge["label"]}"'),1)
                    self.assertIn(edge["label"]+" → `"+edge["p"]+".id`",body)
                count += len(actual)
                links += len(fk)
        self.assertEqual((count,links),(454,86))


if __name__ == "__main__":
    unittest.main(verbosity=2)
