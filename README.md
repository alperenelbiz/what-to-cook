# What to Cook

A SwiftUI app for Mac and iPhone that answers "what can I cook with what I have?". It keeps a pantry (each
ingredient is simply at home or not), a recipe collection, and a shopping list, and sorts every recipe by how many of
its ingredients are missing.

There is no server and no account. Everything lives in plain JSON files in a folder you choose (iCloud Drive by
default), so the Mac and the iPhone share it, and a small Python tool can add recipes to the same folder. The
interface is Turkish.

![A recipe on the Mac](docs/screenshots/mac-recipe.jpg)

<p align="center">
  <img src="docs/screenshots/iphone-recipes.jpg" width="250" alt="Recipes sorted by what is missing">
  &nbsp;
  <img src="docs/screenshots/iphone-recipe.jpg" width="250" alt="A recipe page on the iPhone">
  &nbsp;
  <img src="docs/screenshots/iphone-shopping.jpg" width="250" alt="The shopping list with its undo bar">
</p>

## What it does

- **Recipes by readiness.** Every recipe falls into *Hemen yapabilirsin* (nothing missing), *Biraz eksik* (one or
  two missing) or *Alışveriş gerek* (three or more). A row of dots shows which of its ingredients you have.
- **Recipe page.** Ingredients split into missing, at home and not linked; nutrition per serving when known; numbered
  steps; the source. Add a recipe by hand, with a photo from the camera, the library or a file.
- **Pantry.** One switch per ingredient, grouped by category, with a filter for what is at home or missing.
- **Shopping list.** One tap adds a recipe's missing ingredients; the same ingredient from two recipes stays one row.
  Checking an item marks it at home, with a few seconds to undo. Free-text items too.
- **Mac and iPhone.** A split view on the Mac, a tab bar on the iPhone, the same folder on both.
- **Sync.** Every read and write goes through `NSFileCoordinator`. Pantry, ingredient and shopping files merge entry
  by entry (the later change wins, deletions included), and a recipe edited on two devices offline keeps the newest
  version and saves the other beside it.

## Requirements

- macOS 27 and Xcode 27 (Swift 6). The iPhone build targets iOS 27.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): the `.xcodeproj` is generated from `project.yml`.
- No third-party Swift packages. The recipe tool needs Python 3.13 and [uv](https://github.com/astral-sh/uv).

## Build and run

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig   # put your Apple team ID in it
xcodegen
open WhatToCook.xcodeproj
```

A Debug build never touches iCloud Drive: it uses `Application Support/WhatToCook-Debug/`, or `<root>/folder` when
launched with `-store <root>`. A Release build asks for the folder on first launch.

Change the bundle identifier prefix in `project.yml` (`bundleIdPrefix`) before you sign it with your own team.

```sh
scripts/install-mac.sh        # Release build into /Applications
scripts/install-iphone.sh     # Release build onto the one paired iPhone (a free account signs for 7 days)
```

## Tests

```sh
xcodebuild test -scheme WhatToCook   -destination 'platform=macOS'   # unit tests
xcodebuild test -scheme WhatToCookUI -destination 'platform=macOS'   # Mac UI tests (they take the pointer)
scripts/ui-test-phone.sh                                             # iPhone UI tests in the Simulator
uv run pytest -q                                                     # the recipe tool
```

## The data folder

```
ingredients.json   every ingredient, with its category
pantry.json        which ingredients are at home
shopping.json      the shopping list
recipes/<id>.json  one file per recipe
images/<id>.jpg    recipe photos
```

Every file carries `"version": 1`. Keys the app does not know are kept when it rewrites a file, and a file with a
newer version is read-only.

## Adding recipes with `wtc.py`

`scripts/wtc.py` adds recipes and ingredients to the folder without touching what is already there (standard library
only):

```sh
uv run scripts/wtc.py ingredients                      # the ingredients, with ids and categories
uv run scripts/wtc.py validate recipe.json             # check a recipe before adding it
uv run scripts/wtc.py add-recipe recipe.json --photo photo.jpg --create-ingredients
uv run scripts/wtc.py pantry-add items.json            # mark ingredients as at home
```

A minimal recipe:

```json
{"name": "Mercimek köftesi", "type": "starter", "servings": 4, "minutes": 40,
 "lines": [{"text": "Yarım demet maydanoz", "ingredient": "Maydanoz", "category": "vegetable"}],
 "steps": ["Mercimeği yıka."], "source": {"kind": "book", "text": "Kitap, s. 84"}}
```

Use `--folder <path>` (or `WTC_FOLDER`) to work on a copy instead of the iCloud Drive folder.

## License

MIT, see [LICENSE](LICENSE). Recipes you add are your own data and are not part of this repository.
