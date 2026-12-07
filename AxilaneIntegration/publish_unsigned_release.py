#!/usr/bin/env python3
"""Publish a validated, credential-free unsigned IPA from trusted Main only."""
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

from validate_ipa_layout import verify

def require(ok, message):
    if not ok:
        raise SystemExit(message)

def gh(*args):
    return subprocess.run(["gh", *args], text=True, capture_output=True, check=True).stdout

def main():
    require(os.environ.get("GITHUB_REPOSITORY") == "oooooohmygad/Axilane", "wrong repository")
    require(os.environ.get("GITHUB_REF") == "refs/heads/main", "publication is Main-only")
    for key in ("AXILANE_MFI_VALIDATED",
                "AXILANE_MFI_REMEDIATED", "AXILANE_DISTRIBUTION_AUTHORIZED"):
        require(os.environ.get(key) == "true", "publication blocked: " + key)
    sha = os.environ.get("GITHUB_SHA", "")
    require(re.fullmatch(r"[a-f0-9]{40}", sha), "missing immutable source commit")
    require(subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() == sha, "checkout mismatch")
    cfg = json.loads(Path("Sync/upstreams.json").read_text())["identity"]
    require(cfg["release_enabled"] and cfg["release_repository"] == os.environ["GITHUB_REPOSITORY"], "release disabled")
    expected = cfg["release_candidate"]
    version = expected["version"]
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version), "invalid version")
    require(isinstance(expected["build"], int) and expected["build"] > 0, "invalid build")
    tag = "v" + version
    require(expected["tag"] == tag and expected["ipa"] == "Axilane-" + version + ".ipa", "metadata mismatch")
    root = Path(sys.argv[1]).resolve(strict=True)
    ipa = root / expected["ipa"]
    checksum = root / "SHA256SUMS.txt"
    license_file = root / "NinebotDash-LICENSE.txt"
    notice_file = root / "NinebotDash-NOTICE.txt"
    require(set(p.name for p in root.iterdir()) == {ipa.name, checksum.name, license_file.name, notice_file.name}, "unexpected release files")
    digest = verify(ipa, expected, allow_mfi=True, expected_mfi=True)
    require(checksum.read_text() == f"{digest}  {ipa.name}\n", "artifact checksum mismatch")
    require(license_file.stat().st_size > 0 and notice_file.stat().st_size > 0, "missing attribution")
    repo = cfg["release_repository"]
    # Existing releases are immutable; rebuilds must use a new three-part version.
    existing = subprocess.run(["gh", "release", "view", tag, "--repo", repo, "--json", "isDraft,tagName,assets"], text=True, capture_output=True)
    if existing.returncode == 0:
        found = json.loads(existing.stdout)
        require(not found["isDraft"] and any(a["name"] == ipa.name for a in found["assets"]), "existing incomplete release; review manually")
        print(f"{tag} already published; no assets or tag changed.")
        return
    remote_sha = gh("api", f"repos/{repo}/git/ref/heads/main", "--jq", ".object.sha").strip()
    require(remote_sha == sha, "Main advanced during build; release not published")
    # Never repoint or reuse a pre-existing tag without a matching published release.
    tags = json.loads(gh("api", f"repos/{repo}/git/matching-refs/tags/{tag}"))
    require(not any(x["ref"] == "refs/tags/" + tag for x in tags), "existing tag requires manual review")
    pin = json.loads(Path("AxilaneIntegration/FullRuntimeLock.json").read_text())["commit"]
    date = subprocess.check_output(["git", "show", "-s", "--format=%cs", sha], text=True).strip()
    changes = expected.get("changes", [])
    require(isinstance(changes, list) and all(isinstance(x, str) and x.strip() and "\n" not in x and "<!--" not in x for x in changes), "invalid release changes")
    change_notes = "### 更新内容\n" + "\n".join("- " + x for x in changes) + "\n\n" if changes else ""
    notes = root.parent / "release-notes.md"
    notes.write_text(
        f"## Axilane {version}\n\n" + change_notes +
        "未签名 iOS IPA；下载者自行签名。App Group、Keychain 与 Widget 需签名工具正确处理。"
        "安装及真机功能未在 CI 中验证。安装包已内置 MFi 配件认证材料（certificate.p7b / leaf.cer / private.x963）；"
        "这些材料随公开包分发，任何下载者均可提取，请自行评估相关风险。\n\n"
        f"Modified {date}: Axilane is an unofficial modified integration of NinebotDash, not an official NinebotDash release. "
        f"Original author attribution: Fancy (zyfzsi), https://github.com/zyfzsi/NinebotDash . "
        f"Preserved upstream license and NOTICE are attached. "
        f"Source: https://github.com/{repo}/tree/{sha} ; pinned upstream: https://github.com/zyfzsi/NinebotDash/tree/{pin} . "
        "Third-party theme attributions and asset restrictions remain applicable.\n\n"
        f"<!-- Axilane build metadata\nbuild: {expected['build']}\nSHA256: {digest}\nsize: {ipa.stat().st_size}\n-->\n",
        encoding="utf-8",
    )
    # gh creates the release after uploading assets; no clobber or force-tag behavior.
    subprocess.run(["gh", "release", "create", tag, str(ipa), str(checksum),
                    str(license_file), str(notice_file), "--repo", repo,
                    "--target", sha, "--title", expected["name"], "--notes-file", str(notes)], check=True)

if __name__ == "__main__":
    main()
