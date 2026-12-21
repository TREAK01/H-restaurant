import sqlite3
import tempfile
import unittest

from store import Store


class StorageTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.store = Store(folder.name)

    def test_bootstrap(self):
        s = Store(self.store.root)
        self.assertEqual(s.family, self.store.family)
        with s.tx() as tx:
            self.assertEqual(tx.first("select count(*) from slot")[0], 3)
            self.assertEqual(
                tx.first("select count(*) from sqlite_schema where type='table'")[0], 48
            )
            for name in ["foreign_keys", "recursive_triggers", "user_version"]:
                self.assertEqual(tx.first("pragma " + name)[0], 1)

    def test_abort(self):
        with self.assertRaises(sqlite3.IntegrityError), self.store.tx() as tx:
            tx.add("account")
            tx.add("member", account_id="missing", nickname="测试")
        with self.store.tx() as tx:
            self.assertIsNone(tx.first("select * from account"))

    def test_unknown_schema(self):
        with self.store.tx() as tx:
            tx.query("pragma user_version=2")
        with self.assertRaises(RuntimeError):
            Store(self.store.root)
        with self.store.tx() as tx:
            self.assertEqual(tx.first("pragma user_version")[0], 2)
