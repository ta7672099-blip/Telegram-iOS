import io
import plistlib
import unittest
from unittest.mock import patch
import zipfile

from configure import configuration
from verify import check_binary, inspect, EXTENSIONS


class ConfigurationTests(unittest.TestCase):
    def test_baseline_does_not_consume_secrets(self):
        config = configuration(dict(MODE="baseline", GITHUB_REPOSITORY_ID="1",
                                    TELEGRAM_API_HASH="ignore"))
        self.assertEqual((config["api_id"], config["api_hash"]), ("0", ""))

    def test_public_personal_build_requires_all_three_secrets(self):
        env = dict(MODE="personal", GITHUB_REPOSITORY_ID="1", VISIBILITY="public",
                   TELEGRAM_API_ID="42", TELEGRAM_API_HASH="a"*32, SWIFTGRAM_IPA_PASSWORD="b"*24)
        for key in ["TELEGRAM_API_ID", "TELEGRAM_API_HASH", "SWIFTGRAM_IPA_PASSWORD"]:
            with self.assertRaises(ValueError):
                configuration({**env, key: ""})
        self.assertNotIn("b"*24, str(configuration(env)))
        self.assertEqual(configuration(env)["api_id"], "42")


class FormatTests(unittest.TestCase):
    def fixture(self, removed=None, with_profile=False):
        result = io.BytesIO()
        with zipfile.ZipFile(result, "w") as archive:
            root = "Payload/Swiftgram.app/"
            if with_profile:
                archive.writestr(root + "embedded.mobileprovision", "test")
            for suffix in [""] + sorted(EXTENSIONS - {removed}):
                path = root
                info = dict(CFBundleIdentifier="test.swiftgram", CFBundleExecutable="Executable",
                            UIDeviceFamily=[1, 2])
                if suffix:
                    path += f"PlugIns/{suffix}.appex/"
                    info["CFBundleIdentifier"] += "." + suffix
                    info["NSExtension"] = dict(NSExtensionPointIdentifier="test")
                archive.writestr(path + "Info.plist", plistlib.dumps(info))
                archive.writestr(path + "Executable", b"fixture")
        return result

    @patch("verify.subprocess.check_output")
    def test_arm64_simulator_rejected(self, output):
        for arch, platform in [("arm64", "IOSSIMULATOR"), ("x86_64", "IOS"), ("arm64", "MACOS")]:
            output.side_effect = [arch, "    platform " + platform + "\n"]
            with self.assertRaises(ValueError):
                check_binary("fixture")

    @patch("verify.check_binary")
    def test_all_extensions_checked(self, check):
        inspect(self.fixture())
        self.assertEqual(check.call_count, 7)
        with self.assertRaises(ValueError):
            inspect(self.fixture(removed="Widget"))
        with self.assertRaises(ValueError):
            inspect(self.fixture(with_profile=True))
