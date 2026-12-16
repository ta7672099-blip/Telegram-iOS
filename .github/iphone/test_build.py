import hashlib
import io
from pathlib import Path
import tempfile
import subprocess
import sys
import plistlib
import unittest
from unittest.mock import patch
import zipfile

from configure import configuration
from unsigned import EMBED, SIGNED, for_unsigned_ipa
from verify import check_binary, inspect, EXTENSIONS


class ConfigurationTests(unittest.TestCase):
    def test_baseline_does_not_consume_secrets(self):
        config = configuration(dict(MODE="baseline", GITHUB_REPOSITORY_ID="1",
                                    TELEGRAM_API_HASH="ignore"))
        self.assertEqual((config["api_id"], config["api_hash"]), ("0", ""))

    def test_development_uses_pinned_test_block_and_ignores_personal_settings(self):
        sample = (b"if (TDESKTOP_API_TEST)\n    set(TDESKTOP_API_ID 42)\n"
                  b"    set(TDESKTOP_API_HASH " + b"a"*32 + b")\nendif()")
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "telegram_options.cmake"
            path.write_bytes(sample)
            env = dict(MODE="test", GITHUB_REPOSITORY_ID="1", RUNNER_TEMP=tmp, VISIBILITY="public")
            with self.assertRaises(ValueError):
                configuration(env)
            with patch("configure.TEST_OPTIONS_SHA256", hashlib.sha256(sample).hexdigest()):
                config = configuration(env)
                self.assertEqual(config["bundle_id"], "org.sg1.SwiftgramTest")
                self.assertEqual((config["api_id"], config["api_hash"]), ("42", "a"*32))
                self.assertEqual(config, configuration(dict(env, TELEGRAM_API_ID="73", TELEGRAM_API_HASH="f"*32)))
                invalid = sample.replace(b"TDESKTOP_API_TEST", b"UNRELATED")
                path.write_bytes(invalid)
                with patch("configure.TEST_OPTIONS_SHA256", hashlib.sha256(invalid).hexdigest()):
                    with self.assertRaises(ValueError):
                        configuration(env)

    def test_public_personal_build_requires_all_three_secrets(self):
        env = dict(MODE="personal", GITHUB_REPOSITORY_ID="1", VISIBILITY="public",
                   TELEGRAM_API_ID="42", TELEGRAM_API_HASH="a"*32, SWIFTGRAM_IPA_PASSWORD="b"*24)
        for key in ["TELEGRAM_API_ID", "TELEGRAM_API_HASH", "SWIFTGRAM_IPA_PASSWORD"]:
            with self.assertRaises(ValueError):
                configuration({**env, key: ""})
        self.assertNotIn("b"*24, str(configuration(env)))
        self.assertEqual(configuration(env)["api_id"], "42")


    def test_single_api_hash_copy_formats(self):
        value = "aB83" * 8
        env = dict(MODE="personal", GITHUB_REPOSITORY_ID="1", VISIBILITY="private", TELEGRAM_API_ID="42")
        for raw in [value, "  " + value + "\n", value + " api_hash", "api_hash: " + value,
                    "API_HASH = '" + value + "'", '"' + value + '"', "api_hash\n" + value]:
            self.assertEqual(configuration(dict(env, TELEGRAM_API_HASH=raw))["api_hash"], value)
        for raw in [value + "1", value[:-1], value + " " + value, value + "\napi_id=42",
                    value[:15] + " " + value[15:], "x" + value, "'" + value + '"']:
            with self.assertRaises(ValueError):
                configuration(dict(env, TELEGRAM_API_HASH=raw))

    def test_preflight_validates_without_writing_or_logging_credentials(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = dict(MODE="preflight", VISIBILITY="public", RUNNER_TEMP=tmp, TELEGRAM_API_ID="1682345",
                       TELEGRAM_API_HASH="ab"*16, SWIFTGRAM_IPA_PASSWORD="hG"*8)
            for replacements in [{}, {"TELEGRAM_API_ID": "2147483648"}, {"TELEGRAM_API_HASH": "z"*32},
                                 {"SWIFTGRAM_IPA_PASSWORD": "b"*15}, {"SWIFTGRAM_IPA_PASSWORD": "hG"*9+"\n"}]:
                args = {**env, **replacements}
                result = subprocess.run([sys.executable, "-I", "-B", str(Path(__file__).with_name("configure.py"))],
                                        env=args, capture_output=True, text=True)
                self.assertEqual(result.returncode, int(bool(replacements)))
                for key in replacements:
                    self.assertIn(key, result.stdout)
                for key in ("TELEGRAM_API_ID", "TELEGRAM_API_HASH", "SWIFTGRAM_IPA_PASSWORD"):
                    self.assertNotIn(args[key], result.stdout + result.stderr)
                self.assertEqual(list(Path(tmp).iterdir()), [])


class UnsignedRuleTests(unittest.TestCase):
    def test_only_app_and_extension_profile_partials_are_conditional(self):
        def stub(name):
            return f"def _ios_{name}_impl(ctx):\n    features = features_support.compute_enabled_features()\n{EMBED}\n"
        source = stub("application") + stub("extension") + stub("unrelated")
        result = for_unsigned_ipa(source)
        self.assertEqual(result.count(SIGNED), 2)
        self.assertTrue(result.endswith(stub("unrelated")))
        self.assertEqual(result.count("provisioning_profile_partial("), 3)
        with self.assertRaises(ValueError):
            for_unsigned_ipa(result)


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
