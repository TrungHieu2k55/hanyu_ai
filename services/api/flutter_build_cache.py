"""Fingerprint Flutter dev builds. Run in the app root, never in production CI."""
import hashlib
import json
import os
import sys
from pathlib import Path


def digest(paths):
    result = hashlib.sha256()
    for root in paths:
        files = sorted(root.rglob("*")) if root.is_dir() else [root]
        for path in files:
            if not path.is_file():
                continue
            result.update(str(path).encode() + b"\0")
            with path.open("rb") as stream:
                result.update(hashlib.file_digest(stream, "sha256").digest())
    return result.hexdigest()


def fingerprint(sdk, args):
    paths = [Path(name) for name in (
        "lib", "assets", "pubspec.yaml", "pubspec.lock", "pubspec_overrides.yaml",
        ".dart_tool/package_config.json", ".flutter-plugins-dependencies",
    )]
    paths.append(sdk / "bin/cache/flutter.version.json")
    flags = [a for a in args if a != "--no-pub"]
    if args[1] == "web":
        paths.append(Path("web"))
    else:
        paths.extend(Path("android", name) for name in (
            "app/src", "app/build.gradle.kts", "gradle", "gradle.properties",
            "settings.gradle.kts", "build.gradle.kts", "gradlew.bat",
        ))
        # Flutter writes these from the command line and pubspec during Gradle builds.
        local = Path("android/local.properties")
        if local.is_file():
            generated = ("flutter.buildMode=", "flutter.versionCode=", "flutter.versionName=")
            flags.extend(line for line in local.read_text(encoding="latin1").splitlines()
                         if not line.startswith(generated))
    return hashlib.sha256(json.dumps([digest(paths), flags]).encode()).hexdigest()


def output(args):
    if args[1] == "web":
        folder = Path("build/web")
        if all((folder / name).is_file() for name in ("index.html", "main.dart.js")):
            return digest([folder])
    else:
        mode = "profile" if "--profile" in args else "debug"
        apk = Path(f"build/app/outputs/flutter-apk/app-{mode}.apk")
        if apk.is_file():
            return digest([apk])
    return None


def check(sdk, args, previous):
    stamp = Path("build") / f".hanyu-{args[1]}.json"
    key = fingerprint(sdk, args)
    if previous == "refresh":
        return key
    if previous != "probe":
        if key == previous and (artifact := output(args)):
            temp = stamp.with_suffix(f".{os.getpid()}.tmp")
            temp.write_text(json.dumps([key, artifact]))
            temp.replace(stamp)
        return
    if stamp.is_file() and "--no-pub" in args:
        stored, artifact = json.loads(stamp.read_text())
        if stored == key and artifact and artifact == output(args):
            return "hit"
    return key


if __name__ == "__main__":
    try:
        print(check(Path(sys.argv[1]), sys.argv[3:], sys.argv[2]) or "")
    except (OSError, ValueError, TypeError, AttributeError):
        print("miss")
