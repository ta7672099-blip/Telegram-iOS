"""Generate BuildConfiguration input outside the checkout, never in the artifact."""
import hashlib
import json
import os
from pathlib import Path
import re


# Telegram publishes this sample specifically for limited development tests.
# Read only the TEST block from a verified file. Never use production app keys.
TEST_OPTIONS_SHA256 = "43d3106c557c8578615a0967d6ad99dc43e08dd65a0093aedec5f9c3a17d0635"


def test_api(options):
    if hashlib.sha256(options).hexdigest() != TEST_OPTIONS_SHA256:
        raise ValueError("Unexpected Telegram test configuration digest")
    match = re.search(
        rb"if \(TDESKTOP_API_TEST\)\s+set\(TDESKTOP_API_ID ([1-9][0-9]*)\)"
        rb"\s+set\(TDESKTOP_API_HASH ([a-f0-9]{32})\)\s+endif\(\)",
        options,
    )
    if not match:
        raise ValueError("Missing Telegram test API block")
    return tuple(value.decode("ascii") for value in match.groups())


def copied_api_hash(raw):
    """Allow a single copied value with optional Telegram field label or quotes."""
    value = raw.strip()
    label = re.fullmatch(r"api_hash(?:\s*[:=]\s*|\s+)(.+)|(.+?)\s+api_hash", value, re.I)
    if label:
        value = (label[1] or label[2]).strip()
    if len(value) >= 2 and value[0] in ("'", '"', "`") and value[-1] == value[0]:
        value = value[1:-1].strip()
    # Do not extract substrings, guess missing characters or combine lines.
    return value


def personal_api(env):
    api_id = env.get("TELEGRAM_API_ID", "")
    api_hash = copied_api_hash(env.get("TELEGRAM_API_HASH", ""))
    problems = []
    if not re.fullmatch(r"[1-9][0-9]{0,9}", api_id) or int(api_id) > 2147483647:
        problems.append("TELEGRAM_API_ID must be a positive decimal integer up to 2147483647.")
    if not re.fullmatch(r"[0-9a-fA-F]{32}", api_hash):
        problems.append("TELEGRAM_API_HASH must contain exactly 32 hexadecimal characters.")
    if env.get("VISIBILITY") != "private":
        password = env.get("SWIFTGRAM_IPA_PASSWORD", "")
        if len(password) < 16 or "\n" in password or "\r" in password:
            problems.append("SWIFTGRAM_IPA_PASSWORD must be a single line of at least 16 characters.")
    if problems:
        raise ValueError(" ".join(problems))
    return api_id, api_hash


def configuration(env):
    testing = env["MODE"] == "test"
    if testing:
        api_id, api_hash = test_api((Path(env["RUNNER_TEMP"]) / "telegram_options.cmake").read_bytes())
    elif env["MODE"] in {"baseline", "validation"}:
        api_id, api_hash = "0", ""
    elif env["MODE"] == "personal":
        api_id, api_hash = personal_api(env)
    else:
        raise ValueError("Unknown build mode")

    product = "SwiftgramTest" if testing else "Swiftgram"
    return dict(bundle_id=f'org.sg{env["GITHUB_REPOSITORY_ID"]}.{product}',
                api_id=api_id, api_hash=api_hash, team_id="0000000000",
                is_internal_build="false", is_appstore_build="false", appstore_id="0",
                app_specific_url_scheme="sgtest" if testing else "sgpersonal", premium_iap_product_id="",
                enable_siri=False, enable_icloud=False, sg_config="")


if __name__ == "__main__":
    os.umask(0o077)
    try:
        if os.environ["MODE"] == "preflight":
            personal_api(os.environ)
            print("Personal build settings passed format checks. Telegram login was not tested.")
        else:
            config = configuration(os.environ)
            if (os.environ["MODE"] == "personal" and os.environ.get("GITHUB_ACTIONS") == "true"
                    and config["api_hash"] != os.environ["TELEGRAM_API_HASH"]):
                # GitHub automatically masks only the as-stored value. Register
                # the validated hex-only value with the runner before Bazel runs.
                print("::add-mask::" + config["api_hash"], flush=True)
            (Path(os.environ["RUNNER_TEMP"]) / "iphone.json").write_text(json.dumps(config))
    except ValueError as error:
        # Only the constant validation messages are safe for the Actions log.
        print(f"::error::{error}")
        raise SystemExit(1) from None
