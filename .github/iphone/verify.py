"""Check the exact Swiftgram.ipa produced by Bazel, including Mach-O platform."""
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import zipfile

EXTENSIONS = {"Share", "NotificationContent", "NotificationService", "SiriIntents",
              "Widget", "BroadcastUpload"}


def check_binary(binary):
    archs = subprocess.check_output(["xcrun", "lipo", "-archs", binary], text=True)
    if archs.split() != ["arm64"]:
        raise ValueError(f"{binary} unexpected architectures {archs}")
    commands = subprocess.check_output(["xcrun", "vtool", "-show-build", binary], text=True)
    if not re.search(r"^\s*platform\s+IOS\s*$", commands, re.M):
        raise ValueError(f"{binary} missing LC_BUILD_VERSION for physical iOS")


def inspect(ipa):
    with zipfile.ZipFile(ipa) as archive, tempfile.TemporaryDirectory() as tmp:
        names = archive.namelist()
        if archive.testzip() is not None or len(set(names)) != len(names):
            raise ValueError("Corrupt archive or duplicate paths")
        if any(name.endswith(".mobileprovision") for name in names):
            raise ValueError("Unexpected provisioning profile")
        apps = [name for name in names if re.fullmatch(r"Payload/[^/]+\.app/Info.plist", name)]
        if len(apps) != 1:
            raise ValueError("Expected one iOS application")
        app = apps[0].removesuffix("/Info.plist")
        plugins = [name for name in names if re.fullmatch(
            re.escape(app) + r"/PlugIns/[^/]+\.appex/Info.plist", name)]
        base = plistlib.loads(archive.read(apps[0]))["CFBundleIdentifier"]
        found = set()
        for path in apps + plugins:
            info = plistlib.loads(archive.read(path))
            identifier = info["CFBundleIdentifier"]
            if path in plugins:
                if not info["NSExtension"]["NSExtensionPointIdentifier"]:
                    raise ValueError(f"Invalid extension {identifier}")
                found.add(identifier.removeprefix(base + "."))
            elif 1 not in info["UIDeviceFamily"]:
                raise ValueError("Missing iPhone device family")
            binary = path.removesuffix("Info.plist") + info["CFBundleExecutable"]
            local = Path(tmp) / "binary"
            local.write_bytes(archive.read(binary))
            check_binary(local)
            print(f"iOS arm64   {identifier}   {binary}")
        if len(plugins) != len(EXTENSIONS) or found != EXTENSIONS:
            raise ValueError(f"Unexpected extension identifiers {found}")


if __name__ == "__main__":
    inspect(sys.argv[1])
