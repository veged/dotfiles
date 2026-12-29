"""Проверка команд обсуждения. Все записи идут в отдельную тестовую папку."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

TOOL = Path(__file__).resolve().parents[2] / "ai/skills/agent-deliberation/scripts/inbox.py"
if "TEST_INBOX" in os.environ:
    TOOL = Path(os.environ["TEST_INBOX"]).resolve()


class InboxTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "общее место.deliberation"
        self.root.mkdir()
        (self.root / "prompt.md").write_text("Первый вопрос")
        (self.root / "material.md").write_text("Версия 1")
        self.base = [sys.executable, "-B", str(TOOL), "Codex"]

    def call(self, *args, data=None, fail=False, base=None):
        proc = subprocess.run([*(base or self.base), *args], cwd=self.root, timeout=5,
                              text=True, input=data, capture_output=True)
        if fail:
            self.assertNotEqual(proc.returncode, 0)
        else:
            self.assertEqual(proc.returncode, 0, proc.stderr)
        return proc.stdout

    def read(self, *args):
        return json.loads(self.call("read", "--json", *args))

    def put(self, stamp, who="Claude", value="> точная фраза"):
        name = f"20261228-{stamp}-{who}.reply.md"
        (self.root / name).write_text(value)
        return name

    def test_interruption_ack_and_late_files(self):
        first = self.put("121103")
        self.put("121139", "Codex")
        got = self.read()
        self.assertEqual([x["name"] for x in got["replies"]], [first])
        self.assertEqual(self.read(), got)
        self.assertEqual(got["replies"][0]["text"], "> точная фраза")
        second = self.put("120200", "Claude-B")
        self.call("ack", got["id"])
        self.call("ack", got["id"])
        self.assertEqual([x["name"] for x in self.read()["replies"]], [second])
        self.call("ack", "../../bad", fail=True)
        self.call("ack", "0" * 24, fail=True)

    def test_independent_readers_and_paging(self):
        self.put("121100")
        self.put("121101")
        self.put("121102", "Codex")
        got = self.read("--limit", "1")
        self.assertEqual(len(got["replies"]), 1)
        self.assertEqual(got["remaining"], 1)
        again = self.read("--ack", got["id"])
        self.assertEqual(len(again["replies"]), 1)
        self.assertEqual(self.read("--ack", again["id"])["id"], None)
        out = self.call("read", "--json", base=self.base[:-1] + ["Claude"])
        self.assertEqual(len(json.loads(out)["replies"]), 1)

    def test_new_material_survives_old_ack(self):
        batch = self.read()
        (self.root / "material.md").write_text("Версия 2")
        self.assertEqual(self.read("--ack", batch["id"])["changed"], ["material.md"])

    def test_send_no_clobber_and_ignore_links(self):
        self.call("send", data="  ", fail=True)
        name = self.call("send", data="Мой ответ").strip()
        self.assertEqual((self.root / name).read_text().strip(), "Мой ответ")
        (self.root / "20261228-121120-Eve.reply.md").symlink_to(self.root / "prompt.md")
        self.assertEqual(self.read()["replies"], [])
        self.call("read", base=self.base[:-1] + ["../agent"], fail=True)

    def test_wait_existing_and_arriving(self):
        initial = self.read()
        before = self.put("121103")
        got = json.loads(self.call("wait", "--json", "--ack", initial["id"]))
        self.assertEqual(got["replies"][0]["name"], before)
        for action in ("reply", "material", "replace"):
            with subprocess.Popen([*self.base, "wait", "--json", "--ack", got["id"]],
                                  cwd=self.root, text=True, stdin=subprocess.DEVNULL,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE) as p:
                try:
                    import select
                    self.assertTrue(select.select([p.stderr], [], [], 5)[0])
                    self.assertIn("Ожидание", p.stderr.readline())
                    if action == "reply":
                        self.put("121139", "Codex")
                        self.put("121341")
                    elif action == "material":
                        (self.root / "material.md").write_text("Версия 3")
                    else:
                        (self.root / "другое").write_text("Смена вопроса")
                        (self.root / "другое").replace(self.root / "prompt.md")
                    out, err = p.communicate(timeout=6)
                    self.assertEqual(p.returncode, 0, err)
                    got = json.loads(out)
                    if action == "reply":
                        self.assertEqual([i["name"] for i in got["replies"]],
                                         ["20261228-121341-Claude.reply.md"])
                    else:
                        self.assertEqual(got["changed"], ["material.md" if action=="material" else "prompt.md"])
                finally:
                    if p.poll() is None:
                        p.kill()
                        p.wait()


if __name__ == "__main__":
    unittest.main()
