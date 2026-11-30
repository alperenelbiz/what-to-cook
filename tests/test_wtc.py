import errno
import json
import os
import shutil
from pathlib import Path

import pytest

import wtc

FIXTURE = Path(__file__).resolve().parent.parent / "WhatToCookTests/Fixtures/folder-basic"
MERCIMEK = "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b01"


@pytest.fixture
def folder(tmp_path):
    dest = tmp_path / "What to Cook"
    shutil.copytree(FIXTURE, dest)
    return dest


def write_recipe(tmp_path, lines, name="Test tarifi", **extra):
    recipe = {"name": name, "type": "soup", "lines": lines, "steps": ["Pişir."], **extra}
    path = tmp_path / "in.json"
    path.write_text(json.dumps(recipe, ensure_ascii=False), encoding="utf-8")
    return path


def ingredients(folder):
    return json.loads((folder / "ingredients.json").read_text(encoding="utf-8"))


def run(folder, *args):
    return wtc.main(["--folder", str(folder), *args])


def test_add_recipe_links_existing_ingredient_by_name(folder, tmp_path, capsys):
    src = write_recipe(tmp_path, [
        {"text": "1 bardak mercimek", "ingredient": "KIRMIZI MERCİMEK"},
        {"text": "maydanoz", "ingredientId": "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b03"},
    ])
    before = ingredients(folder)
    assert run(folder, "add-recipe", str(src)) == 0
    rid = capsys.readouterr().out.strip().splitlines()[-1]
    recipe = json.loads((folder / "recipes" / f"{rid}.json").read_text(encoding="utf-8"))
    assert recipe["lines"][0] == {"text": "1 bardak mercimek", "ingredientId": MERCIMEK}
    assert ingredients(folder) == before


def test_unknown_ingredient_fails_without_flag_and_writes_nothing(folder, tmp_path):
    before = (folder / "ingredients.json").read_bytes()
    recipes_before = sorted(os.listdir(folder / "recipes"))
    src = write_recipe(tmp_path, [{"text": "tuz", "ingredient": "Tuz", "category": "spice"}])
    assert run(folder, "add-recipe", str(src)) == 1
    assert (folder / "ingredients.json").read_bytes() == before
    assert sorted(os.listdir(folder / "recipes")) == recipes_before


def test_create_ingredients_adds_with_changed(folder, tmp_path, capsys):
    src = write_recipe(tmp_path, [
        {"text": "tuz", "ingredient": "Tuz", "category": "spice"},
        {"text": "1 tutam tuz", "ingredient": "tuz", "category": "spice"},
    ])
    assert run(folder, "add-recipe", str(src), "--create-ingredients") == 0
    rid = capsys.readouterr().out.strip().splitlines()[-1]
    entries = ingredients(folder)["ingredients"]
    new = [e for e in entries if e["name"] == "Tuz"]
    assert len(new) == 1 and new[0]["category"] == "spice"
    assert wtc.DATE_RE.fullmatch(new[0]["changed"])
    recipe = json.loads((folder / "recipes" / f"{rid}.json").read_text(encoding="utf-8"))
    assert [l["ingredientId"] for l in recipe["lines"]] == [new[0]["id"]] * 2
    assert recipe["version"] == 1 and recipe["id"] == rid
    assert all("ingredient" not in l and "category" not in l for l in recipe["lines"])


def test_existing_entries_untouched(folder, tmp_path):
    before = ingredients(folder)["ingredients"]
    src = write_recipe(tmp_path, [{"text": "tuz", "ingredient": "Tuz", "category": "spice"}])
    assert run(folder, "add-recipe", str(src), "--create-ingredients") == 0
    after = ingredients(folder)["ingredients"]
    for old in before:
        match = next(e for e in after if e["id"] == old["id"])
        assert json.dumps(match, sort_keys=True) == json.dumps(old, sort_keys=True)
    assert len(after) == len(before) + 1


def test_retry_when_file_changes_between_read_and_write(folder, tmp_path, monkeypatch):
    calls = []

    def touch_once():
        if calls:
            return
        calls.append(1)
        data = ingredients(folder)
        data["ingredients"].append(
            {"id": "other-device", "name": "Kimyon", "category": "spice", "changed": "2026-11-30T10:00:00.000Z"})
        (folder / "ingredients.json").write_text(json.dumps(data), encoding="utf-8")

    monkeypatch.setattr(wtc, "_before_replace", touch_once)
    src = write_recipe(tmp_path, [{"text": "tuz", "ingredient": "Tuz", "category": "spice"}])
    assert run(folder, "add-recipe", str(src), "--create-ingredients") == 0
    names = {e["name"] for e in ingredients(folder)["ingredients"]}
    assert {"Kimyon", "Tuz"} <= names
    assert not list(folder.glob("*.tmp*")) and not list(folder.glob(".*tmp*"))


def test_gives_up_after_three_changes_and_writes_nothing(folder, tmp_path, monkeypatch):
    count = []

    def touch_always():
        count.append(1)
        data = ingredients(folder)
        data["ingredients"].append(
            {"id": f"x{len(count)}", "name": f"X{len(count)}", "category": "other",
             "changed": "2026-11-30T10:00:00.000Z"})
        (folder / "ingredients.json").write_text(json.dumps(data), encoding="utf-8")

    monkeypatch.setattr(wtc, "_before_replace", touch_always)
    recipes_before = sorted(os.listdir(folder / "recipes"))
    src = write_recipe(tmp_path, [{"text": "tuz", "ingredient": "Tuz", "category": "spice"}])
    assert run(folder, "add-recipe", str(src), "--create-ingredients") == 1
    assert len(count) == 3
    assert "Tuz" not in {e["name"] for e in ingredients(folder)["ingredients"]}
    assert sorted(os.listdir(folder / "recipes")) == recipes_before


def test_validate_reports_bad_type_and_empty_lines(tmp_path, capsys):
    path = tmp_path / "bad.json"
    path.write_text(json.dumps({"name": "X", "type": "pasta", "lines": [], "steps": ["a"]}), encoding="utf-8")
    assert wtc.main(["validate", str(path)]) == 1
    out = capsys.readouterr().out.strip().splitlines()
    assert len(out) == 2
    assert any("type" in l for l in out) and any("lines" in l for l in out)


def test_folder_resolution_order(monkeypatch, tmp_path):
    default = Path.home() / "Library/Mobile Documents/com~apple~CloudDocs/What to Cook"
    assert wtc.resolve_folder(None, {}) == default
    assert wtc.resolve_folder(None, {"WTC_FOLDER": "/env"}) == Path("/env")
    assert wtc.resolve_folder("/arg", {"WTC_FOLDER": "/env"}) == Path("/arg")


def test_turkish_fold_matches_dotted_and_dotless_i(folder, tmp_path):
    assert wtc.tr_fold("ISPANAK") == wtc.tr_fold("Ispanak")
    assert wtc.tr_fold("İNCİR") == wtc.tr_fold("İncir")
    assert wtc.tr_fold("İNCİR") != wtc.tr_fold("INCIR")
    src = write_recipe(tmp_path, [{"text": "ince bulgur", "ingredient": "İNCE BULGUR"}])
    assert run(folder, "add-recipe", str(src)) == 0
    assert ingredients(folder)["ingredients"][1]["id"].endswith("b02")


def test_ingredients_lists_live_sorted_by_category_then_name(folder, capsys):
    data = ingredients(folder)
    data["ingredients"].append({"id": "d", "name": "Eski", "category": "carb",
                                "changed": "2026-11-01T10:00:00Z", "deleted": True})
    (folder / "ingredients.json").write_text(json.dumps(data), encoding="utf-8")
    assert run(folder, "ingredients") == 0
    rows = [l.split("\t") for l in capsys.readouterr().out.strip().splitlines()]
    assert [r[2] for r in rows] == ["Kırmızı mercimek", "İnce bulgur", "Maydanoz", "Taze soğan"]
    assert [r[1] for r in rows] == ["protein", "carb", "vegetable", "vegetable"]
    assert all(r[2] != "Eski" for r in rows)


def test_refuses_ingredients_file_with_other_version(folder, tmp_path):
    data = ingredients(folder)
    data["version"] = 2
    (folder / "ingredients.json").write_text(json.dumps(data), encoding="utf-8")
    before = (folder / "ingredients.json").read_bytes()
    src = write_recipe(tmp_path, [{"text": "tuz", "ingredient": "Tuz", "category": "spice"}])
    assert run(folder, "add-recipe", str(src), "--create-ingredients") == 1
    assert (folder / "ingredients.json").read_bytes() == before


def test_add_recipe_never_overwrites_existing_recipe(folder, tmp_path):
    existing = folder / "recipes" / "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e01.json"
    before = existing.read_bytes()
    src = write_recipe(tmp_path, [{"text": "x", "ingredientId": MERCIMEK}], id="7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e01")
    assert run(folder, "add-recipe", str(src)) == 1
    assert existing.read_bytes() == before


def test_photo_is_scaled_into_images(folder, tmp_path, capsys):
    import subprocess
    png = tmp_path / "big.png"
    subprocess.run(["sips", "-s", "format", "png", "-z", "2400", "3200",
                    "/System/Library/Desktop Pictures/Solid Colors/Black.png", "--out", str(png)],
                   capture_output=True)
    if not png.exists():
        pytest.skip("no source image for sips")
    src = write_recipe(tmp_path, [{"text": "x", "ingredientId": MERCIMEK}])
    assert run(folder, "add-recipe", str(src), "--photo", str(png)) == 0
    rid = capsys.readouterr().out.strip().splitlines()[-1]
    assert (folder / "images" / f"{rid}.jpg").exists()
    recipe = json.loads((folder / "recipes" / f"{rid}.json").read_text(encoding="utf-8"))
    assert recipe["image"] == f"{rid}.jpg"


def _leftovers(folder):
    return [p for p in folder.rglob("*") if p.name.endswith(".tmp")]


def test_link_not_supported_falls_back_to_exclusive_create(folder, tmp_path, monkeypatch, capsys):
    def no_link(*a, **k):
        raise OSError(errno.EPERM, "not permitted")

    monkeypatch.setattr(os, "link", no_link)
    src = write_recipe(tmp_path, [{"text": "x", "ingredientId": MERCIMEK}])
    assert run(folder, "add-recipe", str(src)) == 0
    rid = capsys.readouterr().out.strip().splitlines()[-1]
    assert (folder / "recipes" / f"{rid}.json").exists()
    assert not _leftovers(folder)


def test_fallback_still_refuses_existing_target(folder, tmp_path, monkeypatch):
    monkeypatch.setattr(os, "link", lambda *a, **k: (_ for _ in ()).throw(OSError(errno.ENOTSUP, "no")))
    existing = folder / "recipes" / "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e01.json"
    before = existing.read_bytes()
    src = write_recipe(tmp_path, [{"text": "x", "ingredientId": MERCIMEK}], id="7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e01")
    assert run(folder, "add-recipe", str(src)) == 1
    assert existing.read_bytes() == before
    assert not _leftovers(folder)


def test_existing_image_refused_and_nothing_written(folder, tmp_path):
    import subprocess
    (folder / "images").mkdir()
    img = folder / "images" / "fixed-id.jpg"
    img.write_bytes(b"old")
    png = tmp_path / "p.png"
    subprocess.run(["sips", "-s", "format", "png", "-z", "20", "20",
                    "/System/Library/Desktop Pictures/Solid Colors/Black.png", "--out", str(png)],
                   capture_output=True)
    if not png.exists():
        pytest.skip("no source image for sips")
    before = (folder / "ingredients.json").read_bytes()
    recipes = sorted(os.listdir(folder / "recipes"))
    src = write_recipe(tmp_path, [{"text": "tuz", "ingredient": "Tuz", "category": "spice"}], id="fixed-id")
    assert run(folder, "add-recipe", str(src), "--photo", str(png), "--create-ingredients") == 1
    assert img.read_bytes() == b"old"
    assert (folder / "ingredients.json").read_bytes() == before
    assert sorted(os.listdir(folder / "recipes")) == recipes
    assert not _leftovers(folder)


def test_input_image_key_is_dropped(folder, tmp_path, capsys):
    src = write_recipe(tmp_path, [{"text": "x", "ingredientId": MERCIMEK}], image="../x")
    assert run(folder, "add-recipe", str(src)) == 0
    rid = capsys.readouterr().out.strip().splitlines()[-1]
    assert "image" not in json.loads((folder / "recipes" / f"{rid}.json").read_text(encoding="utf-8"))


def test_unexpected_error_is_one_line_exit_1(folder, tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(wtc, "cmd_ingredients", lambda f: (_ for _ in ()).throw(RuntimeError("boom")))
    assert run(folder, "ingredients") == 1
    assert capsys.readouterr().out.strip() == "unexpected error: RuntimeError: boom"


# --- final review fixes ----------------------------------------------------------------------


@pytest.mark.parametrize("constant", ["NaN", "Infinity", "-Infinity"])
def test_input_with_non_finite_constant_is_refused(folder, tmp_path, constant, capsys):
    path = tmp_path / "in.json"
    path.write_text('{"name": "X", "type": "soup", "lines": [{"text": "tuz", "ingredient": "Maydanoz"}], '
                    f'"steps": ["a"], "nutrition": {{"kcal": {constant}}}}}', encoding="utf-8")
    recipes_before = sorted(os.listdir(folder / "recipes"))
    assert run(folder, "add-recipe", str(path)) == 1
    assert "not readable JSON" in capsys.readouterr().out
    assert sorted(os.listdir(folder / "recipes")) == recipes_before


def test_validate_rejects_non_finite_numbers_and_dump_refuses_nan():
    recipe = {"name": "X", "type": "soup", "lines": [{"text": "a"}], "steps": [], "nutrition": {"kcal": float("nan")}}
    assert any("nutrition.kcal" in p for p in wtc.validate_recipe(recipe))
    with pytest.raises(ValueError):
        wtc._dump({"a": float("inf")})


def test_existing_ingredients_file_with_nan_is_not_readable(folder, capsys):
    (folder / "ingredients.json").write_text('{"version": 1, "ingredients": [{"id": "a", "changed": NaN}]}',
                                             encoding="utf-8")
    with pytest.raises(wtc.WtcError):
        wtc._read_ingredients(folder)


@pytest.mark.parametrize("patch", [
    {"nutrition": {"kcal": 100001}}, {"nutrition": {"protein": 1e9}}, {"nutrition": {"carbs": 100001}},
    {"nutrition": {"fat": 100001}}, {"minutes": 10001}, {"servings": 1001},
])
def test_validate_upper_bounds(patch):
    recipe = {"name": "X", "type": "soup", "lines": [{"text": "a"}], "steps": [], **patch}
    assert wtc.validate_recipe(recipe)


def test_validate_accepts_values_at_the_bounds():
    recipe = {"name": "X", "type": "soup", "lines": [{"text": "a"}], "steps": [], "minutes": 10000, "servings": 1000,
              "nutrition": {"kcal": 100000, "protein": 100000, "carbs": 100000, "fat": 100000}}
    assert wtc.validate_recipe(recipe) == []


def test_fold_collapses_inner_whitespace(folder, tmp_path):
    assert wtc.tr_fold("Taze  soğan") == wtc.tr_fold("Taze soğan")
    assert wtc.tr_fold("  Taze \t soğan\n") == "taze soğan"
    src = write_recipe(tmp_path, [{"text": "soğan", "ingredient": "Taze  soğan"}])
    assert run(folder, "add-recipe", str(src)) == 0


def test_lost_write_after_replace_is_detected_and_added_again(folder, tmp_path, monkeypatch):
    original = ingredients(folder)
    calls = []

    def writer_drops_entry():
        # Another writer rewrites the file from its stale copy right after our rename: our new entry is gone.
        if calls:
            return
        calls.append(1)
        (folder / "ingredients.json").write_text(json.dumps(original), encoding="utf-8")

    monkeypatch.setattr(wtc, "_after_replace", writer_drops_entry)
    src = write_recipe(tmp_path, [{"text": "tuz", "ingredient": "Tuz", "category": "spice"}])
    assert run(folder, "add-recipe", str(src), "--create-ingredients") == 0
    names = [e["name"] for e in ingredients(folder)["ingredients"]]
    assert names.count("Tuz") == 1
    assert len(calls) == 1


def test_lost_write_every_time_gives_up(folder, tmp_path, monkeypatch):
    original = ingredients(folder)
    monkeypatch.setattr(wtc, "_after_replace", lambda: (folder / "ingredients.json").write_text(
        json.dumps(original), encoding="utf-8"))
    src = write_recipe(tmp_path, [{"text": "tuz", "ingredient": "Tuz", "category": "spice"}])
    assert run(folder, "add-recipe", str(src), "--create-ingredients") == 1
    assert list((folder / "recipes").glob("*.json")).__len__() == 2


# --- set-photo ---------------------------------------------------------------------------------

KOFTE = "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e02"


def _bmp(path, width=40, height=30, rgb=(200, 90, 20)):
    """A tiny 24-bit BMP made with the standard library, so the test needs no system image."""
    import struct
    row = bytes(rgb[::-1]) * width
    row += b"\0" * ((4 - len(row) % 4) % 4)
    pixels = row * height
    header = struct.pack("<2sIHHI", b"BM", 54 + len(pixels), 0, 0, 54)
    info = struct.pack("<IiiHHIIiiII", 40, width, height, 1, 24, 0, len(pixels), 2835, 2835, 0, 0)
    path.write_bytes(header + info + pixels)
    return path


def _give_photo(folder, recipe_id, data=b"old-photo"):
    """Gives a fixture recipe a photo, as add-recipe --photo would have."""
    path = folder / "recipes" / f"{recipe_id}.json"
    recipe = json.loads(path.read_text(encoding="utf-8"))
    recipe["image"] = f"{recipe_id}.jpg"
    path.write_text(json.dumps(recipe, ensure_ascii=False), encoding="utf-8")
    (folder / "images").mkdir(exist_ok=True)
    (folder / "images" / f"{recipe_id}.jpg").write_bytes(data)


def test_set_photo_replaces_and_keeps_a_backup(folder, tmp_path, capsys):
    _give_photo(folder, KOFTE)
    recipe_before = (folder / "recipes" / f"{KOFTE}.json").read_bytes()
    assert run(folder, "set-photo", KOFTE, str(_bmp(tmp_path / "new.bmp"))) == 0
    new = (folder / "images" / f"{KOFTE}.jpg").read_bytes()
    assert new != b"old-photo" and new[:3] == b"\xff\xd8\xff"  # a JPEG
    backups = list((folder / "images").glob(f"{KOFTE}.previous-*.jpg"))
    assert len(backups) == 1 and backups[0].read_bytes() == b"old-photo"
    assert (folder / "recipes" / f"{KOFTE}.json").read_bytes() == recipe_before
    assert _leftovers(folder) == []


def test_set_photo_refuses_unknown_recipe(folder, tmp_path, capsys):
    assert run(folder, "set-photo", "no-such-id", str(_bmp(tmp_path / "new.bmp"))) == 1
    assert "no recipe" in capsys.readouterr().out


def test_set_photo_refuses_recipe_without_photo(folder, tmp_path, capsys):
    assert run(folder, "set-photo", KOFTE, str(_bmp(tmp_path / "new.bmp"))) == 1
    assert "has no photo" in capsys.readouterr().out
    assert not (folder / "images" / f"{KOFTE}.jpg").exists()


def test_set_photo_refuses_a_photo_named_for_another_recipe(folder, tmp_path, capsys):
    _give_photo(folder, KOFTE)
    path = folder / "recipes" / f"{KOFTE}.json"
    recipe = json.loads(path.read_text(encoding="utf-8"))
    recipe["image"] = "shared.jpg"
    path.write_text(json.dumps(recipe, ensure_ascii=False), encoding="utf-8")
    assert run(folder, "set-photo", KOFTE, str(_bmp(tmp_path / "new.bmp"))) == 1
    assert (folder / "images" / f"{KOFTE}.jpg").read_bytes() == b"old-photo"


def test_set_photo_refuses_newer_recipe_file(folder, tmp_path, capsys):
    _give_photo(folder, KOFTE)
    path = folder / "recipes" / f"{KOFTE}.json"
    recipe = json.loads(path.read_text(encoding="utf-8"))
    recipe["version"] = 2
    path.write_text(json.dumps(recipe, ensure_ascii=False), encoding="utf-8")
    assert run(folder, "set-photo", KOFTE, str(_bmp(tmp_path / "new.bmp"))) == 1
    assert (folder / "images" / f"{KOFTE}.jpg").read_bytes() == b"old-photo"


def test_set_photo_refuses_path_like_id(folder, tmp_path, capsys):
    assert run(folder, "set-photo", "../x", str(_bmp(tmp_path / "new.bmp"))) == 1
    assert _leftovers(folder) == []


def test_photo_smaller_than_the_limit_is_not_enlarged(folder, tmp_path):
    import subprocess
    _give_photo(folder, KOFTE)
    assert run(folder, "set-photo", KOFTE, str(_bmp(tmp_path / "small.bmp", width=40, height=30))) == 0
    out = subprocess.run(["sips", "-g", "pixelWidth", str(folder / "images" / f"{KOFTE}.jpg")],
                         capture_output=True, text=True).stdout
    assert "pixelWidth: 40" in out


def test_replaced_photo_is_readable_by_others(folder, tmp_path):
    _give_photo(folder, KOFTE)
    assert run(folder, "set-photo", KOFTE, str(_bmp(tmp_path / "new.bmp"))) == 0
    assert (folder / "images" / f"{KOFTE}.jpg").stat().st_mode & 0o777 == 0o644


# --- pantry-add ----------------------------------------------------------------------------------

MAYDANOZ = "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b03"
SOGAN = "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b04"


def pantry(folder):
    return json.loads((folder / "pantry.json").read_text(encoding="utf-8"))


def write_items(tmp_path, items):
    path = tmp_path / "items.json"
    path.write_text(json.dumps(items, ensure_ascii=False), encoding="utf-8")
    return path


def test_pantry_add_marks_existing_present_by_folded_name(folder, tmp_path, capsys):
    src = write_items(tmp_path, [{"ingredient": "MAYDANOZ"}, {"ingredient": "taze soğan"}])
    assert run(folder, "pantry-add", str(src)) == 0
    items = pantry(folder)["items"]
    assert items[MAYDANOZ]["present"] is True and items[SOGAN]["present"] is True
    assert wtc.DATE_RE.fullmatch(items[MAYDANOZ]["changed"])
    assert items[MAYDANOZ]["changed"] > "2026-11-01T10:00:00Z"
    assert "2 marked present" in capsys.readouterr().out


def test_pantry_add_leaves_present_entries_and_others_untouched(folder, tmp_path):
    before = pantry(folder)["items"]
    src = write_items(tmp_path, [{"ingredient": "Kırmızı mercimek"}])
    assert run(folder, "pantry-add", str(src)) == 0
    after = pantry(folder)["items"]
    assert after == before  # already present: nothing changes, not even `changed`


def test_pantry_add_creates_missing_ingredient_with_category(folder, tmp_path):
    src = write_items(tmp_path, [{"ingredient": "Türk kahvesi", "category": "other"}])
    assert run(folder, "pantry-add", str(src)) == 0
    created = [e for e in ingredients(folder)["ingredients"] if e["name"] == "Türk kahvesi"]
    assert len(created) == 1 and created[0]["category"] == "other"
    assert pantry(folder)["items"][created[0]["id"]]["present"] is True


def test_pantry_add_unknown_without_category_writes_nothing(folder, tmp_path, capsys):
    ing_before = (folder / "ingredients.json").read_bytes()
    pantry_before = (folder / "pantry.json").read_bytes()
    src = write_items(tmp_path, [{"ingredient": "Maydanoz"}, {"ingredient": "Türk kahvesi"}])
    assert run(folder, "pantry-add", str(src)) == 1
    assert "Türk kahvesi" in capsys.readouterr().out
    assert (folder / "ingredients.json").read_bytes() == ing_before
    assert (folder / "pantry.json").read_bytes() == pantry_before


def test_pantry_add_keeps_unknown_keys(folder, tmp_path):
    data = pantry(folder)
    data["future"] = {"x": 1}
    data["items"][MAYDANOZ]["note"] = "keep me"
    (folder / "pantry.json").write_text(json.dumps(data), encoding="utf-8")
    assert run(folder, "pantry-add", str(write_items(tmp_path, [{"ingredient": "Maydanoz"}]))) == 0
    after = pantry(folder)
    assert after["future"] == {"x": 1}
    assert after["items"][MAYDANOZ]["note"] == "keep me" and after["items"][MAYDANOZ]["present"] is True


def test_pantry_add_refuses_other_version(folder, tmp_path):
    (folder / "pantry.json").write_text('{"version": 2, "items": {}}', encoding="utf-8")
    before = (folder / "pantry.json").read_bytes()
    assert run(folder, "pantry-add", str(write_items(tmp_path, [{"ingredient": "Maydanoz"}]))) == 1
    assert (folder / "pantry.json").read_bytes() == before


def test_pantry_add_creates_missing_pantry_file(folder, tmp_path):
    (folder / "pantry.json").unlink()
    assert run(folder, "pantry-add", str(write_items(tmp_path, [{"ingredient": "Maydanoz"}]))) == 0
    data = pantry(folder)
    assert data["version"] == 1 and data["items"][MAYDANOZ]["present"] is True
    assert (folder / "pantry.json").stat().st_mode & 0o777 == 0o644


def test_pantry_add_changed_is_after_a_future_stamp(folder, tmp_path):
    data = pantry(folder)
    data["items"][MAYDANOZ]["changed"] = "2099-01-01T00:00:00.000Z"
    (folder / "pantry.json").write_text(json.dumps(data), encoding="utf-8")
    assert run(folder, "pantry-add", str(write_items(tmp_path, [{"ingredient": "Maydanoz"}]))) == 0
    assert pantry(folder)["items"][MAYDANOZ]["changed"] == "2099-01-01T00:00:00.001Z"


def test_pantry_add_retries_when_file_changes(folder, tmp_path, monkeypatch):
    calls = {"n": 0}

    def touch():
        calls["n"] += 1
        if calls["n"] == 1:
            data = pantry(folder)
            data["items"]["other-id"] = {"present": True, "changed": "2026-11-02T10:00:00.000Z"}
            (folder / "pantry.json").write_text(json.dumps(data), encoding="utf-8")
            os.utime(folder / "pantry.json", ns=(1, 1))

    monkeypatch.setattr(wtc, "_before_replace", touch)
    assert run(folder, "pantry-add", str(write_items(tmp_path, [{"ingredient": "Maydanoz"}]))) == 0
    items = pantry(folder)["items"]
    assert items["other-id"]["present"] is True and items[MAYDANOZ]["present"] is True
