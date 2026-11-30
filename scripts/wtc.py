#!/usr/bin/env python3
"""wtc.py: the only way Claude Code adds recipes to the What to Cook folder.

Standard library only. It never edits or removes an existing entry or recipe, and never touches
shopping.json. Every write is atomic (temp file, then rename). The exceptions: set-photo replaces a recipe's own
photo file after keeping the old one beside it, and pantry-add sets `present: true` on pantry entries (it never
marks anything missing and never removes an entry; 2026-11-30).

    uv run scripts/wtc.py [--folder PATH] ingredients
    uv run scripts/wtc.py [--folder PATH] validate RECIPE.json
    uv run scripts/wtc.py [--folder PATH] add-recipe RECIPE.json [--photo PATH] [--create-ingredients]
    uv run scripts/wtc.py [--folder PATH] set-photo RECIPE_ID PHOTO
    uv run scripts/wtc.py [--folder PATH] pantry-add ITEMS.json
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import subprocess
import sys
import tempfile
import unicodedata
import uuid
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any, Mapping

FILE_VERSION = 1
MAX_TRIES = 3
CATEGORIES = ["protein", "carb", "vegetable", "fruit", "spice", "oilSauce", "dairy", "other"]
TYPES = ["soup", "main", "starter", "salad", "dessert", "breakfast", "other"]
SOURCE_KINDS = ["book", "url"]
NUTRITION_KEYS = ["kcal", "protein", "carbs", "fat"]
MAX_NUTRITION = 100000
MAX_MINUTES = 10000
MAX_SERVINGS = 1000
DATE_RE = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z")


class WtcError(Exception):
    """A failure that ends the run with exit code 1; `problems` are printed one per line."""

    def __init__(self, *problems: str) -> None:
        super().__init__("; ".join(problems))
        self.problems = list(problems)


def _before_replace() -> None:
    """Hook between writing the temp file and checking the mtime (tests patch it)."""


def _after_replace() -> None:
    """Hook right after the rename, before the verification read (tests patch it)."""


def _reject_constant(name: str) -> Any:
    raise ValueError(f"{name} is not valid JSON")


def _loads(text: str) -> Any:
    """json.loads that refuses NaN, Infinity and -Infinity (Python accepts them, Swift's decoder does not)."""
    return json.loads(text, parse_constant=_reject_constant)


# --- helpers ---------------------------------------------------------------------------------


def tr_fold(text: str) -> str:
    """Turkish case folding: I becomes dotless ı and İ becomes i, before lowercasing."""
    text = unicodedata.normalize("NFC", text)
    text = text.replace("I", "ı").replace("İ", "i").lower()
    return " ".join(text.split())


def now_iso() -> str:
    return datetime.now(UTC).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def resolve_folder(folder_arg: str | None, environ: Mapping[str, str]) -> Path:
    if folder_arg:
        return Path(folder_arg)
    if environ.get("WTC_FOLDER"):
        return Path(environ["WTC_FOLDER"])
    return Path.home() / "Library/Mobile Documents/com~apple~CloudDocs/What to Cook"


def _dump(data: Any) -> bytes:
    return (json.dumps(data, indent=2, ensure_ascii=False, allow_nan=False) + "\n").encode("utf-8")


def _atomic_write(dest: Path, data: bytes) -> None:
    fd, tmp = tempfile.mkstemp(dir=dest.parent, prefix=f".{dest.name}.", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.chmod(tmp, 0o644)  # mkstemp makes 0600; the folder's other files are 0644
        os.replace(tmp, dest)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise


def _create_noclobber(target: Path, data: bytes, label: str) -> None:
    """Creates `target` with `data`, failing if it exists. Same-folder temp then `os.link`; where the
    filesystem refuses hard links, falls back to an exclusive create. Never leaves a temp file."""
    staged = target.parent / f".{target.name}.{uuid.uuid4().hex}.tmp"
    try:
        with open(staged, "wb") as handle:
            handle.write(data)
            handle.flush()
            os.fsync(handle.fileno())
        try:
            os.link(staged, target)
        except FileExistsError as error:
            raise WtcError(f"{label} already exists; add-recipe never overwrites") from error
        except OSError:
            try:
                with open(target, "xb") as handle:
                    handle.write(data)
                    handle.flush()
                    os.fsync(handle.fileno())
            except FileExistsError as error:
                raise WtcError(f"{label} already exists; add-recipe never overwrites") from error
    finally:
        staged.unlink(missing_ok=True)


def _plain_name(name: str) -> bool:
    return bool(name) and not name.startswith(".") and "/" not in name and "\\" not in name and "\0" not in name


def _is_number(value: Any) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


# --- ingredients.json ------------------------------------------------------------------------


def _read_ingredients(folder: Path) -> tuple[dict[str, Any], int | None]:
    path = folder / "ingredients.json"
    if not path.exists():
        return {"version": FILE_VERSION, "ingredients": []}, None
    mtime = path.stat().st_mtime_ns
    try:
        data = _loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise WtcError(f"ingredients.json is not readable: {error}") from error
    if not isinstance(data, dict) or data.get("version") != FILE_VERSION:
        raise WtcError(f"ingredients.json has version {data.get('version') if isinstance(data, dict) else None!r}, "
                       f"not {FILE_VERSION}: refusing to write it")
    if not isinstance(data.get("ingredients", []), list):
        raise WtcError("ingredients.json: 'ingredients' is not a list")
    data.setdefault("ingredients", [])
    return data, mtime


def _live(data: dict[str, Any]) -> list[dict[str, Any]]:
    return [e for e in data["ingredients"] if isinstance(e, dict) and not e.get("deleted")]


def _find_by_name(entries: list[dict[str, Any]], name: str) -> dict[str, Any] | None:
    folded = tr_fold(name)
    matches = [e for e in entries if tr_fold(str(e.get("name", ""))) == folded]
    if len(matches) > 1:
        raise WtcError(f"ingredient name {name!r} matches {len(matches)} ingredients; use ingredientId")
    return matches[0] if matches else None


def add_ingredients(folder: Path, wanted: dict[str, str]) -> dict[str, str]:
    """Adds the missing names. `wanted` maps a folded name to "<category>\\t<name>".

    Returns folded name -> id for every name, existing or new. Existing entries are never changed.

    A plain rename cannot be made atomic against the app: an app write that lands between the mtime check and
    `os.replace` is lost on disk (the app still has it in memory and writes it again at its next ingredient save).
    So after the rename the file is read again and every entry of the first read, and every added one, must still
    be there; if not, the whole add is tried again, at most MAX_TRIES times.
    """
    path = folder / "ingredients.json"
    for _ in range(MAX_TRIES):
        data, mtime = _read_ingredients(folder)
        live = _live(data)
        expected = {e["id"] for e in data["ingredients"] if isinstance(e, dict) and "id" in e}
        ids: dict[str, str] = {}
        added = False
        for folded, spec in wanted.items():
            category, name = spec.split("\t", 1)
            existing = _find_by_name(live, name)
            if existing:
                ids[folded] = existing["id"]
                continue
            entry = {"id": str(uuid.uuid4()), "name": name, "category": category, "changed": now_iso()}
            data["ingredients"].append(entry)
            expected.add(entry["id"])
            ids[folded] = entry["id"]
            added = True
        if not added:
            return ids
        fd, tmp = tempfile.mkstemp(dir=folder, prefix=".ingredients.json.", suffix=".tmp")
        replaced = False
        try:
            with os.fdopen(fd, "wb") as handle:
                handle.write(_dump(data))
            _before_replace()
            current = path.stat().st_mtime_ns if path.exists() else None
            if current == mtime:
                os.replace(tmp, path)
                replaced = True
        finally:
            Path(tmp).unlink(missing_ok=True)
        if replaced:
            _after_replace()
            after, _ = _read_ingredients(folder)
            present = {e["id"] for e in after["ingredients"] if isinstance(e, dict) and "id" in e}
            if expected <= present:
                return ids
    raise WtcError(f"ingredients.json kept changing during {MAX_TRIES} tries; check it with `wtc.py ingredients`")


# --- pantry.json -----------------------------------------------------------------------------


def _read_pantry(folder: Path) -> tuple[dict[str, Any], int | None]:
    path = folder / "pantry.json"
    if not path.exists():
        return {"version": FILE_VERSION, "items": {}}, None
    mtime = path.stat().st_mtime_ns
    try:
        data = _loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise WtcError(f"pantry.json is not readable: {error}") from error
    if not isinstance(data, dict) or data.get("version") != FILE_VERSION:
        raise WtcError(f"pantry.json has version {data.get('version') if isinstance(data, dict) else None!r}, "
                       f"not {FILE_VERSION}: refusing to write it")
    if not isinstance(data.get("items", {}), dict):
        raise WtcError("pantry.json: 'items' is not an object")
    data.setdefault("items", {})
    return data, mtime


def _stamp_after(previous: Any) -> str:
    """now, or 1 ms after `previous` when that is later (a clock behind the other device's)."""
    stamp = datetime.now(UTC)
    if isinstance(previous, str):
        try:
            prev = datetime.fromisoformat(previous.replace("Z", "+00:00"))
            if prev.tzinfo is None:
                prev = prev.replace(tzinfo=UTC)
            stamp = max(stamp, prev + timedelta(milliseconds=1))
        except ValueError:
            pass
    return stamp.isoformat(timespec="milliseconds").replace("+00:00", "Z")


def mark_present(folder: Path, ids: list[str]) -> int:
    """Sets `present: true` on every id that is not present yet; returns how many changed.

    It never sets anything missing and never removes an entry; other keys are kept. The write is the same
    mtime-checked rename as ingredients.json, read again afterwards, tried at most MAX_TRIES times.
    """
    path = folder / "pantry.json"
    for _ in range(MAX_TRIES):
        data, mtime = _read_pantry(folder)
        items = data["items"]
        changed = 0
        for ingredient_id in ids:
            entry = items.get(ingredient_id)
            if isinstance(entry, dict) and entry.get("present") is True:
                continue
            entry = dict(entry) if isinstance(entry, dict) else {}
            entry["present"] = True
            entry["changed"] = _stamp_after(entry.get("changed"))
            items[ingredient_id] = entry
            changed += 1
        if changed == 0:
            return 0
        fd, tmp = tempfile.mkstemp(dir=folder, prefix=".pantry.json.", suffix=".tmp")
        replaced = False
        try:
            with os.fdopen(fd, "wb") as handle:
                handle.write(_dump(data))
            os.chmod(tmp, 0o644)
            _before_replace()
            current = path.stat().st_mtime_ns if path.exists() else None
            if current == mtime:
                os.replace(tmp, path)
                replaced = True
        finally:
            Path(tmp).unlink(missing_ok=True)
        if replaced:
            _after_replace()
            after, _ = _read_pantry(folder)
            if all(isinstance(after["items"].get(i), dict) and after["items"][i].get("present") is True for i in ids):
                return changed
    raise WtcError(f"pantry.json kept changing during {MAX_TRIES} tries; nothing more was written")


# --- validation ------------------------------------------------------------------------------


def validate_recipe(recipe: Any) -> list[str]:
    if not isinstance(recipe, dict):
        return ["recipe: must be a JSON object"]
    problems: list[str] = []
    name = recipe.get("name")
    if not isinstance(name, str) or not name.strip():
        problems.append("name: required, a non-empty string")
    if recipe.get("type") not in TYPES:
        problems.append(f"type: {recipe.get('type')!r} is not one of {', '.join(TYPES)}")
    for key, limit in (("servings", MAX_SERVINGS), ("minutes", MAX_MINUTES)):
        if key in recipe and (not isinstance(recipe[key], int) or isinstance(recipe[key], bool)
                              or not 0 <= recipe[key] <= limit):
            problems.append(f"{key}: must be a whole number from 0 to {limit}")
    lines = recipe.get("lines")
    if not isinstance(lines, list) or not lines:
        problems.append("lines: required, a non-empty list")
    else:
        for i, line in enumerate(lines):
            if not isinstance(line, dict):
                problems.append(f"lines[{i}]: must be an object")
                continue
            if not isinstance(line.get("text"), str) or not line["text"].strip():
                problems.append(f"lines[{i}].text: required, a non-empty string")
            if "ingredientId" in line and not isinstance(line["ingredientId"], str):
                problems.append(f"lines[{i}].ingredientId: must be a string")
            if "ingredient" in line and (not isinstance(line["ingredient"], str) or not line["ingredient"].strip()):
                problems.append(f"lines[{i}].ingredient: must be a non-empty string")
            if "ingredient" in line and "ingredientId" in line:
                problems.append(f"lines[{i}]: give ingredientId or ingredient, not both")
            if "category" in line and line["category"] not in CATEGORIES:
                problems.append(f"lines[{i}].category: {line['category']!r} is not one of {', '.join(CATEGORIES)}")
    steps = recipe.get("steps")
    if not isinstance(steps, list) or not all(isinstance(s, str) for s in steps):
        problems.append("steps: required, a list of strings")
    nutrition = recipe.get("nutrition")
    if nutrition is not None:
        if not isinstance(nutrition, dict):
            problems.append("nutrition: must be an object")
        else:
            for key in NUTRITION_KEYS:
                if key in nutrition and (not _is_number(nutrition[key]) or not 0 <= nutrition[key] <= MAX_NUTRITION):
                    problems.append(f"nutrition.{key}: must be a number from 0 to {MAX_NUTRITION}")
    source = recipe.get("source")
    if source is not None:
        if not isinstance(source, dict):
            problems.append("source: must be an object")
        else:
            if source.get("kind") not in SOURCE_KINDS:
                problems.append(f"source.kind: {source.get('kind')!r} is not one of {', '.join(SOURCE_KINDS)}")
            if not isinstance(source.get("text"), str) or not source["text"].strip():
                problems.append("source.text: required, a non-empty string")
    if "note" in recipe and not isinstance(recipe["note"], str):
        problems.append("note: must be a string")
    if "id" in recipe and (not isinstance(recipe["id"], str) or not _plain_name(recipe["id"])):
        problems.append("id: must be a plain name (no slash, not hidden)")
    return problems


def _load_recipe(path: str) -> Any:
    try:
        return _loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise WtcError(f"{path}: not readable JSON: {error}") from error


# --- photo -----------------------------------------------------------------------------------


def _scale_photo(source: Path, work_dir: Path) -> Path:
    if not source.is_file():
        raise WtcError(f"photo: {source} is not a file")
    out = work_dir / "photo.jpg"
    # Scale down to 1600 px on the long edge, never up: enlarging adds no detail, only bytes.
    size = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(source)], capture_output=True, text=True)
    edges = [int(v) for v in re.findall(r"pixel(?:Width|Height): (\d+)", size.stdout)]
    resize = ["-Z", "1600"] if not edges or max(edges) > 1600 else []
    result = subprocess.run(
        ["sips", *resize, "-s", "format", "jpeg", "-s", "formatOptions", "80", str(source), "--out", str(out)],
        capture_output=True, text=True,
    )
    if result.returncode != 0 or not out.exists():
        raise WtcError(f"photo: sips failed: {(result.stderr or result.stdout).strip()}")
    return out


# --- commands --------------------------------------------------------------------------------


def cmd_ingredients(folder: Path) -> int:
    data, _ = _read_ingredients(folder)
    order = {c: i for i, c in enumerate(CATEGORIES)}
    rows = sorted(_live(data), key=lambda e: (order.get(e.get("category"), len(order)), tr_fold(str(e.get("name")))))
    for e in rows:
        print(f"{e['id']}\t{e.get('category')}\t{e.get('name')}")
    return 0


def cmd_validate(path: str) -> int:
    problems = validate_recipe(_load_recipe(path))
    for line in problems:
        print(line)
    return 1 if problems else 0


def cmd_add_recipe(folder: Path, path: str, photo: str | None, create: bool) -> int:
    if not folder.is_dir():
        raise WtcError(f"folder {folder} does not exist")
    recipe = _load_recipe(path)
    problems = validate_recipe(recipe)
    if problems:
        raise WtcError(*problems)

    recipes_dir = folder / "recipes"
    recipe_id = recipe.get("id") or str(uuid.uuid4())
    target = recipes_dir / f"{recipe_id}.json"
    if target.exists():
        raise WtcError(f"recipes/{recipe_id}.json already exists; add-recipe never overwrites")

    if photo and (folder / "images" / f"{recipe_id}.jpg").exists():
        raise WtcError(f"images/{recipe_id}.jpg already exists; add-recipe never overwrites")

    data, _ = _read_ingredients(folder)
    live = _live(data)
    live_ids = {e["id"] for e in live}
    problems = []
    to_create: dict[str, str] = {}
    for i, line in enumerate(recipe["lines"]):
        if "ingredientId" in line and line["ingredientId"] not in live_ids:
            problems.append(f"lines[{i}].ingredientId: {line['ingredientId']!r} is not a live ingredient")
        if "ingredient" in line:
            name = line["ingredient"].strip()
            if _find_by_name(live, name) is not None:
                continue
            if not create:
                problems.append(f"lines[{i}].ingredient: {name!r} matches no ingredient (use --create-ingredients)")
            elif "category" not in line:
                problems.append(f"lines[{i}].category: required to create {name!r}")
            else:
                folded = tr_fold(name)
                if folded in to_create and to_create[folded].split("\t", 1)[0] != line["category"]:
                    problems.append(f"lines[{i}]: {name!r} is given two different categories")
                to_create.setdefault(folded, f"{line['category']}\t{name}")
    if problems:
        raise WtcError(*problems)

    with tempfile.TemporaryDirectory() as work:
        scaled = _scale_photo(Path(photo), Path(work)) if photo else None
        ids = add_ingredients(folder, {f: s for f, s in to_create.items()}) if to_create else {}

        lines = []
        for line in recipe["lines"]:
            out = {k: v for k, v in line.items() if k not in ("ingredient", "category")}
            if "ingredient" in line:
                name = line["ingredient"].strip()
                existing = _find_by_name(live, name)
                out["ingredientId"] = existing["id"] if existing else ids[tr_fold(name)]
            lines.append(out)

        stamp = now_iso()
        result: dict[str, Any] = {"version": FILE_VERSION, "id": recipe_id}
        result.update({k: v for k, v in recipe.items() if k not in ("id", "version", "lines", "created", "updated", "image")})
        result["lines"] = lines
        result["created"] = stamp
        result["updated"] = stamp

        image_dest = folder / "images" / f"{recipe_id}.jpg"
        if scaled:
            result["image"] = image_dest.name
        recipes_dir.mkdir(exist_ok=True)

        # Recipe first, photo last; both are created without clobbering anything.
        _create_noclobber(target, _dump(result), f"recipes/{recipe_id}.json")
        if scaled:
            (folder / "images").mkdir(exist_ok=True)
            _create_noclobber(image_dest, scaled.read_bytes(), f"images/{recipe_id}.jpg")
    print(recipe_id)
    return 0


def cmd_set_photo(folder: Path, recipe_id: str, photo: str) -> int:
    """Replaces the photo of an existing recipe. The one write wtc.py makes over an existing file:
    only `images/<id>.jpg`, only when the recipe already names that file, after keeping the old one
    as `images/<id>.previous-<yyyyMMdd-HHmmss>.jpg`. The recipe file itself is never written."""
    if not _plain_name(recipe_id):
        raise WtcError(f"set-photo: '{recipe_id}' is not a recipe id")
    recipe_path = folder / "recipes" / f"{recipe_id}.json"
    if not recipe_path.is_file():
        raise WtcError(f"set-photo: no recipe with id {recipe_id}")
    try:
        recipe = _loads(recipe_path.read_text(encoding="utf-8"))
    except (ValueError, WtcError) as error:
        raise WtcError(f"set-photo: recipes/{recipe_id}.json is not readable") from error
    if not isinstance(recipe, dict) or recipe.get("version") != FILE_VERSION:
        raise WtcError(f"set-photo: recipes/{recipe_id}.json is not version {FILE_VERSION}; the app keeps it read-only")
    name = f"{recipe_id}.jpg"
    if "image" not in recipe:
        raise WtcError(f"set-photo: the recipe has no photo; add one in the app (Düzenle)")
    if recipe["image"] != name:
        raise WtcError(f"set-photo: the recipe's photo is '{recipe['image']}', not {name}; change it in the app")

    images = folder / "images"
    target = images / name
    with tempfile.TemporaryDirectory() as work:
        scaled = _scale_photo(Path(photo), Path(work))
        data = scaled.read_bytes()
        images.mkdir(exist_ok=True)
        if target.exists():
            stamp = datetime.now(UTC).strftime("%Y%m%d-%H%M%S")
            backup = images / f"{recipe_id}.previous-{stamp}.jpg"
            _create_noclobber(backup, target.read_bytes(), f"images/{backup.name}")
        _atomic_write(target, data)
    print(f"images/{name}")
    return 0


def cmd_pantry_add(folder: Path, path: str) -> int:
    """Marks the listed ingredients present. Input: [{"ingredient": "<name>", "category"?: "<id>"}, …]. A name with
    no live ingredient needs a category and is created first; if any lacks one, nothing is written."""
    try:
        items = _loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise WtcError(f"{path}: {error}") from error
    if not isinstance(items, list) or not items:
        raise WtcError(f"{path}: expected a non-empty list of {{\"ingredient\": name}}")
    data, _ = _read_ingredients(folder)
    live = _live(data)
    problems: list[str] = []
    wanted: dict[str, str] = {}
    for index, item in enumerate(items, 1):
        name = item.get("ingredient") if isinstance(item, dict) else None
        if not isinstance(name, str) or not name.strip():
            problems.append(f"item {index}: 'ingredient' must be a name")
            continue
        name = " ".join(name.split())
        category = item.get("category")
        if category is not None and category not in CATEGORIES:
            problems.append(f"item {index}: category {category!r} is not one of {', '.join(CATEGORIES)}")
            continue
        existing = _find_by_name(live, name)
        if existing is None and category is None:
            problems.append(f"item {index}: no ingredient named {name!r}; give it a 'category' to create it")
            continue
        wanted[tr_fold(name)] = f"{existing['category'] if existing else category}\t{name}"
    if problems:
        raise WtcError(*problems)
    created_before = {e.get("id") for e in data["ingredients"] if isinstance(e, dict)}
    ids = add_ingredients(folder, wanted)
    created = len(set(ids.values()) - created_before)
    changed = mark_present(folder, list(dict.fromkeys(ids.values())))
    print(f"{changed} marked present, {len(ids) - changed} already present, {created} ingredients created")
    return 0


# --- entry point -----------------------------------------------------------------------------


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="wtc.py", description="Recipe tool for the What to Cook folder.")
    parser.add_argument("--folder", help="data folder (else $WTC_FOLDER, else iCloud Drive/What to Cook)")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("ingredients", help="list live ingredients: id, category, name")
    p_validate = sub.add_parser("validate", help="check a recipe JSON file")
    p_validate.add_argument("recipe")
    p_add = sub.add_parser("add-recipe", help="add a recipe file to the folder")
    p_add.add_argument("recipe")
    p_add.add_argument("--photo")
    p_add.add_argument("--create-ingredients", action="store_true")
    p_set = sub.add_parser("set-photo", help="replace an existing recipe's photo (the old one is kept)")
    p_set.add_argument("recipe_id")
    p_set.add_argument("photo")
    p_pantry = sub.add_parser("pantry-add", help="mark ingredients present in the pantry (never marks missing)")
    p_pantry.add_argument("items")
    args = parser.parse_args(argv)

    try:
        if args.command == "validate":
            return cmd_validate(args.recipe)
        folder = resolve_folder(args.folder, os.environ)
        if args.command == "ingredients":
            return cmd_ingredients(folder)
        if args.command == "set-photo":
            return cmd_set_photo(folder, args.recipe_id, args.photo)
        if args.command == "pantry-add":
            return cmd_pantry_add(folder, args.items)
        return cmd_add_recipe(folder, args.recipe, args.photo, args.create_ingredients)
    except WtcError as error:
        for problem in error.problems:
            print(problem)
        return 1
    except Exception as error:  # noqa: BLE001 - one line, exit 1, never a traceback
        print(f"unexpected error: {type(error).__name__}: {error}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
