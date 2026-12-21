from contextlib import ExitStack
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from start import LOCAL, addresses, bind, identity, prepare_tls, start
from store import Store


class LauncherTests(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.root = Path(d.name) / "独立 测试目录"

    def test_restart(self):
        s = Store(self.root)
        with (
            patch("builtins.input", return_value="operator"),
            patch("start.getpass.getpass", return_value="test-only-value"),
        ):
            identity(s)
        der = prepare_tls(s, LOCAL)
        other = Store(self.root)
        with patch("builtins.input", side_effect=AssertionError):
            identity(other)
            self.assertEqual(addresses(self.root), LOCAL)
        self.assertEqual(other.family, s.family)
        self.assertEqual(prepare_tls(other, LOCAL), der)
        with other.tx() as tx:
            self.assertEqual(tx.first("select count(*) from admin")[0], 1)

    def test_incomplete(self):
        self.root.mkdir()
        marker = self.root / "identity.key"
        marker.write_bytes(b"test")
        with self.assertRaises(RuntimeError):
            start(self.root)
        self.assertEqual(marker.read_bytes(), b"test")
        self.assertFalse((self.root / "family.sqlite").exists())

    def test_in_use(self):
        with ExitStack() as stack:
            sock = bind(stack, LOCAL, 0)
            sock.listen(1)
            with self.assertRaises(RuntimeError):
                bind(stack, LOCAL, sock.getsockname()[1])

    def test_self_check(self):
        start(self.root, True)
        self.assertTrue((self.root / "pairing.json").is_file())
