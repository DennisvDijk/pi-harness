#!/usr/bin/env bash
# Profile separation checks. Exit 1 on a hard violation.
#   profile-policy.sh models <profile.json> <models.json>
#   profile-policy.sh remote <profile.json> <remote-url>
set -eu
CMD=${1:?models|remote}
PROFILE=${2:?profile.json}
TARGET=${3:-}

python3 - "$CMD" "$PROFILE" "$TARGET" <<'PY'
import json, sys
cmd, profile_path, target = sys.argv[1:]
profile = json.load(open(profile_path))
policy = profile.get("modelPolicy") or {}
errors = []
warnings = []

def placeholders(items):
    return [x for x in items if "REPLACE" in x]

if cmd == "models":
    doc = json.load(open(target))
    blob = json.dumps(doc)
    providers = (doc.get("providers") or {})
    hosts = []
    for name, p in providers.items():
        hosts.append(p.get("baseUrl") or "")
        key = p.get("apiKey") or ""
        if isinstance(key, str) and (key.startswith("sk-") or key.startswith("sk_")):
            errors.append(f"{name}: apiKey looks like a literal secret")
        for banned in policy.get("forbidKeychainServices") or []:
            if banned in key and "REPLACE" not in banned:
                errors.append(f"{name}: apiKey uses a keychain service reserved for another profile ({banned})")
    hostblob = "\n".join(hosts)
    for banned in policy.get("forbidHostSubstrings") or []:
        if "REPLACE" in banned:
            # The placeholder is the template company or home-inference host. Matching it in the
            # opposite profile's models file is a real cross-over of the template.
            if banned in hostblob:
                errors.append(f"models baseUrl contains {banned}, which this profile forbids")
        elif banned in hostblob:
            errors.append(f"models baseUrl contains forbidden host {banned}")
    required = [r for r in (policy.get("requireHostSubstrings") or []) if r]
    if required and providers:
        if not any(r in hostblob for r in required):
            errors.append("models baseUrl matches none of the profile's required hosts: " + ", ".join(required))
    # Work must not grow a second provider family.
    if profile.get("companyGateway") is True:
        for name in providers:
            if name not in ("company-litellm", "fake"):
                errors.append(f"work profile provider {name} is not company-litellm")
    if profile.get("companyGateway") is False:
        for name in providers:
            if "litellm" in name or "azure" in name:
                errors.append(f"personal profile must not define provider {name}")
elif cmd == "remote":
    url = target or ""
    denied = [d for d in (profile.get("deniedRemoteSubstrings") or []) if "REPLACE" not in d]
    allowed = [a for a in (profile.get("allowedRemoteSubstrings") or []) if "REPLACE" not in a]
    for d in denied:
        if d and d in url:
            errors.append(f"remote {url} matches denied substring {d}")
    if allowed and url and not any(a in url for a in allowed):
        errors.append(f"remote {url} matches none of the configured allowlist")
    if any("REPLACE" in d for d in (profile.get("deniedRemoteSubstrings") or [])):
        warnings.append("deniedRemoteSubstrings still contains REPLACE placeholders; set your real company host")
else:
    errors.append("unknown command")

for w in warnings:
    print("warn " + w)
for e in errors:
    print("fail " + e)
sys.exit(1 if errors else 0)
PY
