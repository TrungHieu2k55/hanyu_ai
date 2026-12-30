"""Dev launcher cache regression checks using isolated app folders."""
import unittest
from contextlib import chdir
from pathlib import Path
from tempfile import TemporaryDirectory

from flutter_build_cache import check


class BuildCacheTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(chdir(self.enterContext(TemporaryDirectory())))
        self.sdk = Path("sdk")
        self.args = ["build", "web", "--release", "--no-pub"]
        for name in ("lib/main.dart", "build/web/index.html", "build/web/main.dart.js"):
            path = Path(name)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("original")

    def probe(self):
        return check(self.sdk, self.args, "probe")

    def record(self):
        check(self.sdk, self.args, self.probe())
        self.assertEqual(self.probe(), "hit")

    def test_web_inputs_and_output(self):
        self.record()
        for name in ("lib/main.dart", "pubspec.lock", "assets/a", "web/index.html",
                     "build/web/main.dart.js", "build/web/extra"):
            path = Path(name)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("changed")
            self.assertNotEqual(self.probe(), "hit")
            self.record()
        Path("build/web/index.html").unlink()
        self.assertNotEqual(self.probe(), "hit")

    def test_changed_during_build(self):
        before = self.probe()
        Path("lib/main.dart").write_text("updated")
        check(self.sdk, self.args, before)
        self.assertNotEqual(self.probe(), "hit")

    def test_android(self):
        self.args = ["build", "apk", "--debug", "--no-pub"]
        apk = Path("build/app/outputs/flutter-apk/app-debug.apk")
        apk.parent.mkdir(parents=True)
        apk.write_bytes(b"debug")
        self.record()
        Path("android").mkdir()
        Path("android/gradle.properties").write_text("updated")
        self.assertNotEqual(self.probe(), "hit")
        self.record()
        local = Path("android/local.properties")
        local.write_text("flutter.buildMode=debug")
        self.assertEqual(self.probe(), "hit")
        local.write_text("sdk.dir=new")
        self.assertNotEqual(self.probe(), "hit")
        self.record()
        apk.write_bytes(b"other")
        self.assertNotEqual(self.probe(), "hit")

    def test_config_and_pub(self):
        self.record()
        self.args.append("--dart-define=APP_MODE=online")
        self.assertNotEqual(self.probe(), "hit")
        self.record()
        self.args.remove("--no-pub")
        self.assertNotEqual(self.probe(), "hit")
