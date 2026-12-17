"""Check a game-manifest.json against the schema and the repository it describes.

Plain Python 3.9+, no packages needed. Run from the game repository's root:

    python .agents/skills/game-manifest/scripts/validate_manifest.py            # checks ./game-manifest.json
    python .agents/skills/game-manifest/scripts/validate_manifest.py path/to/game-manifest.json

Exit code 0: valid (warnings may still be printed). 1: errors. The schema (game-manifest.schema.json, next to this
script's folder) is the source of truth; this script implements the subset of JSON Schema it uses, then adds checks a
schema can't make: media files exist, store links look right, placeholders still to fill in.
"""

import json
import pathlib
import re
import sys

SKILL = pathlib.Path(__file__).resolve().parent.parent
SCHEMA = SKILL / "game-manifest.schema.json"

TYPES = {
    "object": dict, "array": list, "string": str, "boolean": bool, "null": type(None),
    "integer": int, "number": (int, float),
}


def type_ok(value, name):
    if name in ("integer", "number") and isinstance(value, bool):
        return False
    if name == "integer" and isinstance(value, float):
        return value.is_integer()
    return isinstance(value, TYPES[name])


def resolve(schema, root):
    while "$ref" in schema:
        ref = schema["$ref"]
        if not ref.startswith("#/"):
            raise ValueError(f"unsupported $ref {ref}")
        node = root
        for part in ref[2:].split("/"):
            node = node[part]
        schema = node
    return schema


def validate(value, schema, root, path, errors):
    """The JSON Schema keywords game-manifest.schema.json uses. Appends 'path: message' strings to errors."""
    schema = resolve(schema, root)
    where = path or "(root)"
    if "const" in schema and value != schema["const"]:
        errors.append(f"{where}: must be {schema['const']!r}")
        return
    if "enum" in schema and value not in schema["enum"]:
        errors.append(f"{where}: {value!r} is not one of {schema['enum']}")
        return
    if "type" in schema:
        names = schema["type"] if isinstance(schema["type"], list) else [schema["type"]]
        if not any(type_ok(value, n) for n in names):
            errors.append(f"{where}: expected {' or '.join(names)}, got {type(value).__name__}")
            return
    if isinstance(value, str):
        if "minLength" in schema and len(value) < schema["minLength"]:
            errors.append(f"{where}: is empty" if schema["minLength"] == 1 else f"{where}: too short")
        if "maxLength" in schema and len(value) > schema["maxLength"]:
            errors.append(f"{where}: {len(value)} characters, at most {schema['maxLength']}")
        if "pattern" in schema and not re.search(schema["pattern"], value):
            errors.append(f"{where}: {value!r} doesn't match {schema['pattern']}")
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        if "minimum" in schema and value < schema["minimum"]:
            errors.append(f"{where}: {value} is below {schema['minimum']}")
    if isinstance(value, list):
        if "minItems" in schema and len(value) < schema["minItems"]:
            errors.append(f"{where}: needs at least {schema['minItems']} items")
        if "maxItems" in schema and len(value) > schema["maxItems"]:
            errors.append(f"{where}: at most {schema['maxItems']} items")
        if schema.get("uniqueItems"):
            seen = [json.dumps(v, sort_keys=True) for v in value]
            if len(seen) != len(set(seen)):
                errors.append(f"{where}: has duplicates")
        if "items" in schema:
            for i, item in enumerate(value):
                validate(item, schema["items"], root, f"{path}[{i}]", errors)
    if isinstance(value, dict):
        for key in schema.get("required", []):
            if key not in value:
                errors.append(f"{where}: missing {key!r}")
        props = schema.get("properties", {})
        for key, item in value.items():
            if key in props:
                validate(item, props[key], root, f"{path}.{key}" if path else key, errors)
            elif schema.get("additionalProperties") is False:
                errors.append(f"{where}: unknown field {key!r}")


def placeholders(value, path=""):
    """Every string that still says TBD or TODO."""
    if isinstance(value, dict):
        for k, v in value.items():
            yield from placeholders(v, f"{path}.{k}" if path else k)
    elif isinstance(value, list):
        for i, v in enumerate(value):
            yield from placeholders(v, f"{path}[{i}]")
    elif isinstance(value, str) and re.search(r"\b(TBD|TODO)\b", value):
        yield path


def check_repo(data, repo, errors, warnings):
    """Checks against the repository and the outside world's URL shapes."""
    players = data.get("players", {})
    if isinstance(players.get("min"), int) and isinstance(players.get("max"), int) and players["min"] > players["max"]:
        errors.append("players: min is more than max")

    media = data.get("media", {}) or {}
    items = [("media.cover", media.get("cover")), ("media.icon", media.get("icon"))]
    items += [(f"media.screenshots[{i}]", s) for i, s in enumerate(media.get("screenshots") or [])]
    for where, ref in items:
        if not ref:
            continue
        if ref.startswith("http://"):
            errors.append(f"{where}: use https, not http")
        elif ref.startswith("https://"):
            continue
        elif ref.startswith("/") or re.match(r"^[A-Za-z]:", ref) or "\\" in ref:
            errors.append(f"{where}: {ref!r} must be a repository-relative path with forward slashes, or an https URL")
        elif not (repo / ref).is_file():
            errors.append(f"{where}: {ref} does not exist")
        elif not ref.lower().endswith((".png", ".jpg", ".jpeg", ".webp", ".gif")):
            warnings.append(f"{where}: {ref} isn't a PNG, JPEG, WebP or GIF")
    if not media.get("screenshots"):
        warnings.append("media.screenshots: none yet (see the game-manifest skill, Screenshots)")

    steam = (data.get("stores") or {}).get("steam") or {}
    if steam:
        url, app = steam.get("url"), steam.get("appId")
        if url:
            m = re.match(r"^https://store\.steampowered\.com/app/(\d+)(/|$)", url)
            if not m:
                errors.append(f"stores.steam.url: {url!r} isn't a store.steampowered.com/app/<id> page")
            elif app is not None and int(m.group(1)) != app:
                errors.append(f"stores.steam: url is for app {m.group(1)} but appId is {app}")
        if steam.get("status") == "available" and not url:
            errors.append("stores.steam: status is available but there is no url")

    purchase = data.get("purchase") or {}
    link = purchase.get("stripePaymentLink")
    if link:
        if not link.startswith("https://"):
            errors.append("purchase.stripePaymentLink: must be an https URL")
        elif not link.startswith("https://buy.stripe.com/"):
            warnings.append("purchase.stripePaymentLink: not a buy.stripe.com link; fine only for a custom Stripe domain")
        if purchase.get("price") is None:
            warnings.append("purchase: a payment link but no price, so the site shows 'Price TBA'")

    version = data.get("version")
    if data.get("prerelease") and not version:
        errors.append("prerelease: true, but there is no version (set both with the game-version skill)")
    if version and not re.match(r"^\d+\.\d+\.\d+$", version):
        warnings.append(f"version: {version!r} isn't major.minor.patch; the Windows installer needs that form")

    play = data.get("playUrl")
    if play and not play.startswith("https://"):
        errors.append("playUrl: must be an https URL")
    if data.get("platforms", {}).get("web") == "available" and not play:
        warnings.append(f"platforms.web is available: check https://posh.games/play/{data.get('slug')}/ really plays it (r2-publish skill)")

    for where in placeholders(data):
        warnings.append(f"{where}: still a placeholder (TBD/TODO)")


def main():
    path = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "game-manifest.json").resolve()
    if not path.is_file():
        sys.exit(f"ERROR {path} does not exist")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        sys.exit(f"ERROR {path.name} isn't valid JSON: {e}")
    schema = json.loads(SCHEMA.read_text(encoding="utf-8"))

    errors, warnings = [], []
    validate(data, schema, schema, "", errors)
    check_repo(data, path.parent, errors, warnings)

    for w in warnings:
        print("WARNING", w)
    for e in errors:
        print("ERROR", e)
    if errors:
        sys.exit(1)
    print(f"OK: {path.name} for {data.get('title')!r} is valid ({len(warnings)} warnings)")


if __name__ == "__main__":
    main()
