"""Align profile embedding with disable_legacy_signing in the pinned rules_apple.

Run in the disposable client checkout only. Keep the upstream requirement
when signing is enabled. No fake .mobileprovision file is ever created.
"""
import hashlib
from pathlib import Path

RULES = Path("build-system/bazel-rules/rules_apple/apple/internal/ios_rules.bzl")
SHA256 = "b6776b1c10a2c965f01259dd95ebe1b045afc5e22b3446b8ae81d44f11c3a7da"
DEVICE = "    if platform_prerequisites.platform.is_device:"
EMBED = DEVICE + """
        processor_partials.append(
            partials.provisioning_profile_partial("""
SIGNED = '    if platform_prerequisites.platform.is_device and "disable_legacy_signing" not in features:'


def for_unsigned_ipa(source):
    for target in ("_ios_application_impl", "_ios_extension_impl"):
        start = source.index("def " + target + "(ctx):")
        end = source.index("\ndef ", start)
        body = source[start:end]
        if body.count(EMBED) != 1 or "features = features_support.compute_enabled_features(" not in body:
            raise ValueError(f"Unexpected rules_apple implementation for {target}")
        source = source[:start] + body.replace(EMBED, EMBED.replace(DEVICE, SIGNED)) + source[end:]
    return source


if __name__ == "__main__":
    data = RULES.read_bytes()
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise SystemExit("Unexpected rules_apple revision. Review the iOS profile partials.")
    RULES.write_text(for_unsigned_ipa(data.decode("utf-8")))
    print("Unsigned iPhone packaging enabled for ios_application and ios_extension")
