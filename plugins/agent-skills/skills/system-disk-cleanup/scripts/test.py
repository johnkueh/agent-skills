import json
import os
import pathlib
import subprocess
import tempfile
import unittest

launcher = pathlib.Path(os.environ.get("DISKLENS_TEST_CLI", pathlib.Path(__file__).with_name("disklens.sh"))).resolve()

class DiskLensTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name).resolve()
        self.env = dict(os.environ, DISKLENS_HOME=str(self.root / "state"))
        self.data = self.root / "folder with spaces"
        self.data.mkdir()

    def cli(self, *args, ok=True):
        result = subprocess.run([launcher, *args], env=self.env, text=True, capture_output=True, timeout=90)
        self.assertEqual(result.returncode == 0, ok, result.stderr)
        return result.stdout

    def scan(self, *args):
        return json.loads(self.cli("scan","--root",self.data,"--min-mb","1","--json",*args))

    def test_sharing(self):
        left = self.data / ".model_cache"
        right = self.data / "models"
        clones = self.data / "node_modules"
        for p in [left,right,clones]:
            p.mkdir()
        payload = os.urandom(2097152)
        (left / "bundle").write_bytes(payload)
        (right / "independent").write_bytes(payload)
        subprocess.run(["/bin/cp","-c",left/"bundle",clones/"clone"],check=True)
        snap = self.scan("--root",clones)
        self.assertEqual(snap["roots"],[str(self.data)])
        entries = {r["path"]:r["bytes"] for r in snap["rows"]}
        self.assertEqual(entries[str(clones)]["privateBytes"],0)
        self.assertGreaterEqual(entries[str(right)]["privateBytes"],len(payload))
        self.assertEqual(entries[str(self.data)]["files"],3)
        groups = json.loads(self.cli("pairs","--json"))
        self.assertTrue(any(len(group)==3 for group in groups))
        handoff=self.cli("export","--under",left)
        self.assertIn(".model_cache",handoff)
        self.assertNotIn("independent",handoff)
        matches = json.loads(self.cli("compare",left,right,"--json"))
        self.assertEqual(len(matches["matches"]),1)
        self.assertEqual(matches["matches"][0]["bytes"],len(payload))
        (right/"independent").write_bytes(os.urandom(len(payload)))
        self.assertEqual(json.loads(self.cli("compare",left,right,"--json"))["matches"],[])
        self.assertEqual((left/"bundle").read_bytes(),payload)

    def test_scope_and_diff(self):
        big = self.data / "file<script>.bin"
        big.write_bytes(os.urandom(1048576))
        os.link(big,self.data / "link")
        (self.data / "cycle").symlink_to(self.data)
        first = self.scan()
        self.assertEqual(first["rows"][0]["bytes"]["files"],1)
        self.assertEqual(first["rows"][0]["bytes"]["privateBytes"],0)
        (self.data / "new").write_bytes(os.urandom(2097152))
        second = self.scan()
        diff=json.loads(self.cli("diff","--json"))
        self.assertTrue(any(c["path"]==str(self.data) and c["allocatedDelta"]==2097152 for c in diff["changes"]))
        self.assertEqual(json.loads(self.cli("findings","--json")),second)
        partial=self.scan("--root",self.root/"missing","--no-save")
        self.assertIn(str(self.root/"missing"),partial["skipped"])
        self.assertEqual(json.loads(self.cli("findings","--json")),second)
        self.cli("delete",big,ok=False)
        self.cli("scan","--root",self.root/"missing",ok=False)
        self.assertTrue(big.exists())

    def test_deterministic_hardlinks(self):
        branches = [self.data / name for name in ["zeta", "alpha", "delta"]]
        for d in branches:
            d.mkdir()
        actual=branches[0]/"A.bin"
        actual.write_bytes(os.urandom(2097152))
        os.link(actual,branches[1]/"B.bin")
        os.link(actual,branches[2]/"C.bin")
        for _ in range(4):
            rows={r["path"]:r["bytes"] for r in self.scan()["rows"]}
            self.assertEqual(rows[str(self.data)]["files"],1)
            self.assertEqual(rows[str(self.data)]["hardLinks"],3)
            self.assertEqual(rows[str(self.data)]["privateBytes"],0)
            self.assertEqual(rows[str(branches[1])]["allocated"],2097152)
            self.assertEqual(rows[str(branches[1]/"B.bin")]["hardLinks"],1)
        self.assertEqual(json.loads(self.cli("diff","--json"))["changes"],[])

    def test_review_groups_and_scoping(self):
        project=self.data/"project"
        external=self.root/"unrelated"
        deep=project/"node_modules"/"package"/"node_modules"
        archived=project/"SourcePackages"/"checkouts"/"project"/"node_modules"
        cache=project/"build"
        project.mkdir()
        (project/".git").mkdir()
        for d in [deep,archived,cache]:
            d.mkdir(parents=True)
            (d/"one").write_bytes(os.urandom(1048576))
        snap=self.scan("--root",external)
        self.assertIn(str(external),snap["skipped"])
        data=json.loads(self.cli("review","--json"))
        self.assertTrue(data["partial"])
        self.assertEqual({g["id"] for g in data["groups"]},{"builds","node","sources"})
        self.assertTrue(all("paths" not in g for g in data["groups"]))
        named=json.loads(self.cli("review","--group","node","--json"))
        group=named["groups"][0]
        self.assertEqual(group["items"],1)
        self.assertEqual(group["paths"][0]["path"],str(project/"node_modules"))
        self.assertEqual(group["total"]["files"],1)
        self.assertNotIn("unrelated",self.cli("findings","--under",project,"--json"))
        self.cli("review","--group","missing",ok=False)
        self.assertEqual(json.loads(self.cli("findings","--kind","repository","--json"))["rows"][0]["path"],str(project))

    def test_external_symlinks_timeout_and_limits(self):
        external=self.root/"outside"/"subdir"
        external.mkdir(parents=True)
        (external/"secret").write_bytes(os.urandom(1048576))
        (self.data/"escape").symlink_to(external.parent)
        (self.data/"here").write_bytes(os.urandom(1048576))
        full=self.scan()
        self.assertEqual(full["rows"][0]["bytes"]["files"],1)
        self.assertNotIn("secret", json.dumps(full))
        self.cli("scan","--root",self.data/"escape"/"subdir",ok=False)
        self.cli("compare",self.data/"escape"/"subdir",self.root/"outside",ok=False)
        self.cli("scan","--root",self.data,"--seconds","0",ok=False)
        self.cli("scan","--seconds","bad",ok=False)
        self.cli("scan","--root",ok=False)
        self.cli("findings","--limit","-1",ok=False)
        self.cli("findings","--json","--other",ok=False)
        self.assertEqual(json.loads(self.cli("findings","--json")),full)
        self.assertEqual(json.loads(self.cli("findings","--limit","1","--json"))["rows"],full["rows"][:1])

    def test_exact_activity(self):
        target=self.data/"busy"
        adjacent=self.data/"busy-other"
        adjacent.mkdir()
        with target.open("w") as handle:
            handle.write("open")
            handle.flush()
            observed=json.loads(self.cli("activity",target,"--json"))
            self.assertGreater(observed["references"],0)
            self.assertTrue(observed["apps"])
            self.assertEqual(json.loads(self.cli("activity",adjacent,"--json"))["references"],0)
        self.assertIn("issue",json.loads(self.cli("activity",self.data/"missing","--json")))
        self.cli("activity",ok=False)

    def test_bad_state_and_untrusted_names(self):
        unusual=self.data/'x"\n\t\u202e.md'
        unusual.write_bytes(os.urandom(1048576))
        full=self.scan()
        self.assertIn(str(unusual),{r["path"] for r in full["rows"]})
        self.assertNotIn("\u202e",self.cli("findings","--under",self.data))
        self.assertIn(str(unusual),[json.loads(line)["path"] for line in self.cli("export","--under",self.data).split("\n") if line.startswith("{")])
        saved=pathlib.Path(self.env["DISKLENS_HOME"])/"latest.json"
        self.assertEqual(saved.stat().st_mode & 0o077,0)
        broken=dict(full)
        broken["rows"]=full["rows"]+full["rows"][:1]
        saved.write_text(json.dumps(broken))
        self.cli("findings",ok=False)
        self.scan()
        self.assertTrue(unusual.exists())

if __name__ == "__main__":
    unittest.main()
