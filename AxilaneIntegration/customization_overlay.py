"""Validate the independent local source layer before generating the product.
No upstream fetch, code execution, credentials, or modification of source files.
"""
import hashlib
import json
import re
from pathlib import PurePosixPath


def fail(condition, message):
    if not condition:
        raise ValueError(message)


def safe_path(value, prefix):
    fail(isinstance(value, str) and value.startswith(prefix), "wrong source owner: " + str(value))
    path = PurePosixPath(value)
    fail(not path.is_absolute() and ".." not in path.parts and str(path) == value
         and path.suffix == ".swift", "invalid source path: " + value)
    return value


def git_blob(data):
    return hashlib.sha1(b"blob " + str(len(data)).encode("ascii") + b"\0" + data).hexdigest()


def protected(path, rules):
    return any(path.startswith(rule) if rule.endswith("/") else path == rule for rule in rules)


def validate_overlay(root, manifest, config, project):
    local = manifest["local_root"]
    fail(local == "Axilane/Customizations/", "local customization root changed")
    rules = config["protected_paths"]
    fail(config["customization_isolation"]["manifest"] == "AxilaneIntegration/CustomizationOverlay.json",
         "customization manifest binding")
    fail(all(rule in rules for rule in manifest["local_owned_roots"]), "unprotected local-owned root")
    fail(local in rules, "unprotected local customization root")
    # Scope exclusions to the Axilane app source stanza, not the Widget target or comments.
    # The reviewed host template has one app source root and only explicit exclusions.
    # Reject an unexpected stanza shape, directory/glob exclusions or duplicate source
    # entries rather than accidentally compiling two copies or omitting local modules.
    match = re.search(r'(?m)^    sources:\n      - path: Axilane\n        excludes:\n((?:          [^\n]*\n)+)    settings:', project)
    fail(match is not None, "missing or unexpected Axilane app source/exclusion stanza")
    excluded = []
    for line in match.group(1).splitlines():
        if line.startswith("          #"):
            continue
        entry = re.fullmatch(r'          - "([^"]+)"', line)
        fail(entry is not None, "unexpected app source exclusion syntax")
        excluded.append(entry.group(1))
    fail(len(excluded) == len(set(excluded)), "duplicate app source exclusion")
    fail(all(x.endswith(".swift") or x in ("Info.plist", "Axilane.entitlements") for x in excluded),
         "unexpected app source exclusion; directory or glob exclusions are not permitted")
    mappings = manifest["replacements"]
    fail(bool(mappings), "empty customization replacement set")
    bases, replacements = set(), set()
    for mapping in mappings:
        base = safe_path(mapping["base_path"], "Axilane/")
        replacement = safe_path(mapping["local_path"], local)
        fail(not base.startswith(local) and base not in bases and replacement not in replacements,
             "duplicate or overlapping replacement: " + base)
        fail(mapping["upstream_family"] == "jihe" and mapping["strategy"] == "explicit_build_replacement",
             "unknown upstream replacement strategy: " + base)
        fail(protected(base, rules) and protected(replacement, rules), "unprotected replacement: " + base)
        fail(base.removeprefix("Axilane/") in excluded, "original not excluded: " + base)
        fail(replacement.removeprefix("Axilane/") not in excluded, "replacement excluded: " + replacement)
        original_file, local_file = root / base, root / replacement
        fail(original_file.is_file() and not original_file.is_symlink(), "original missing or linked: " + base)
        fail(local_file.is_file() and not local_file.is_symlink(), "replacement missing or linked: " + replacement)
        fail(git_blob(original_file.read_bytes()) == mapping["reviewed_base_blob"],
             "base drift; review and port upstream changes before updating lock: " + base)
        bases.add(base)
        replacements.add(replacement)
    fail({x for x in excluded if x.endswith(".swift")} == {x.removeprefix("Axilane/") for x in bases},
         "unmapped Swift source exclusion")
    modules = set()
    for item in manifest.get("local_modules", []):
        path = safe_path(item["path"], local)
        fail(item["owner"] == "local" and path not in modules and path not in replacements,
             "duplicate or nonlocal module: " + path)
        fail((root / path).is_file() and not (root / path).is_symlink()
             and path.removeprefix("Axilane/") not in excluded and protected(path, rules),
             "missing, excluded or unprotected local module: " + path)
        modules.add(path)
    actual = {p.relative_to(root).as_posix() for p in (root / local).rglob("*.swift")}
    fail(actual == replacements | modules, "unregistered local Swift source(s): " + ", ".join(sorted(actual ^ (replacements | modules))))

def validated_project_spec(root):
    """The canonical build entry points fail before touching the upstream checkout."""
    project = (root / "project.yml").read_text(encoding="utf-8")
    manifest = json.loads((root / "AxilaneIntegration/CustomizationOverlay.json").read_text(encoding="utf-8"))
    config = json.loads((root / "Sync/upstreams.json").read_text(encoding="utf-8"))
    validate_overlay(root, manifest, config, project)
    pack = root / "Axilane/Resources/OfflineVehicleModels"
    if pack.is_dir():
        # Preserve models/pic and models/pic3d as bundle subdirectories. The
        # optional personal pack is kept out of public Git and out of Swift sources.
        exclusions = '          - "Axilane.entitlements"\n'
        settings = "    settings:\n      base:\n        PRODUCT_BUNDLE_IDENTIFIER: com.hanlin.axilane\n"
        fail(project.count(exclusions) == 1 and project.count(settings) == 1,
             "offline vehicle pack source anchor changed")
        project = project.replace(exclusions, exclusions + '          - "Resources/OfflineVehicleModels"\n', 1)
        project = project.replace(settings, """      - path: Axilane/Resources/OfflineVehicleModels
        type: folder
        buildPhase: resources
""" + settings, 1)
    return project
