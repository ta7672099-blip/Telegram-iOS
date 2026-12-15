"""Generate BuildConfiguration input outside the checkout, never in the artifact."""
import json
import os
from pathlib import Path
import re


def configuration(env):
    if env["MODE"] in {"baseline", "validation"}:
        api_id, api_hash = "0", ""
    elif env["MODE"] == "personal":
        api_id = env.get("TELEGRAM_API_ID", "")
        api_hash = env.get("TELEGRAM_API_HASH", "")
        if not re.fullmatch(r"[1-9][0-9]{0,9}", api_id) or int(api_id) > 2147483647:
            raise ValueError("Set TELEGRAM_API_ID in Actions secrets")
        if not re.fullmatch(r"[0-9a-fA-F]{32}", api_hash):
            raise ValueError("Set TELEGRAM_API_HASH in Actions secrets")
        if env.get("VISIBILITY") != "private" and len(env.get("SWIFTGRAM_IPA_PASSWORD", "")) < 16:
            raise ValueError("Set SWIFTGRAM_IPA_PASSWORD in Actions secrets (16+ characters)")
    else:
        raise ValueError("Unknown build mode")

    return dict(bundle_id=f'org.sg{env["GITHUB_REPOSITORY_ID"]}.Swiftgram',
                api_id=api_id, api_hash=api_hash, team_id="0000000000",
                is_internal_build="false", is_appstore_build="false", appstore_id="0",
                app_specific_url_scheme="sgpersonal", premium_iap_product_id="",
                enable_siri=False, enable_icloud=False, sg_config="")


if __name__ == "__main__":
    os.umask(0o077)
    config = configuration(os.environ)
    (Path(os.environ["RUNNER_TEMP"]) / "iphone.json").write_text(json.dumps(config))
