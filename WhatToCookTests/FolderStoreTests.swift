import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import WhatToCook

/// The store on a copy of a fixture folder in a temporary directory.
struct FolderStoreTests {
    static let mercimek = "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b01"
    static let bulgur = "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b02"
    static let maydanoz = "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b03"
    static let tazeSogan = "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b04"
    static let corba = "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e01"
    static let kofte = "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e02"

    /// 2026-12-01T10:00:00Z, a day after the fixtures were written.
    static let now = Date(timeIntervalSince1970: 1_796_119_200)

    private func store(_ folder: URL) -> FolderStore { FolderStore(folder: folder, now: { Self.now }) }

    private func json(_ url: URL) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    // MARK: Loading

    @Test func loadsBasicFolder() async throws {
        let snapshot = try await store(try fixtureCopy("folder-basic")).load()
        #expect(snapshot.readOnly.isEmpty)
        let byID = Dictionary(uniqueKeysWithValues: snapshot.ingredients.ingredients.map { ($0.id, $0) })
        #expect(snapshot.ingredients.ingredients.count == 4)
        #expect(byID[Self.mercimek]?.name == "Kırmızı mercimek"); #expect(byID[Self.mercimek]?.category == .protein)
        #expect(byID[Self.bulgur]?.name == "İnce bulgur"); #expect(byID[Self.bulgur]?.category == .carb)
        #expect(byID[Self.maydanoz]?.name == "Maydanoz"); #expect(byID[Self.maydanoz]?.category == .vegetable)
        #expect(byID[Self.tazeSogan]?.name == "Taze soğan"); #expect(byID[Self.tazeSogan]?.category == .vegetable)
        #expect(snapshot.pantry.items[Self.mercimek]?.present == true)
        #expect(snapshot.pantry.items[Self.bulgur]?.present == true)
        #expect(snapshot.pantry.items[Self.maydanoz]?.present != true)
        #expect(snapshot.pantry.items[Self.tazeSogan]?.present != true)

        #expect(snapshot.recipes.count == 2)
        let corba = try #require(snapshot.recipes[Self.corba])
        #expect(corba.name == "Mercimek çorbası")
        #expect(corba.lines.map(\.ingredientId) == [Self.mercimek, Self.bulgur])
        let kofte = try #require(snapshot.recipes[Self.kofte])
        #expect(kofte.name == "Mercimek köftesi")
        #expect(kofte.lines.compactMap(\.ingredientId) == [Self.mercimek, Self.bulgur, Self.maydanoz, Self.tazeSogan])
        #expect(kofte.lines.filter { $0.ingredientId == nil }.map(\.text) == ["su"])
    }

    @Test func aFolderThatIsGoneDoesNotLoadAsEmpty() async throws {
        let gone = tempDir().appending(path: "gone")
        await #expect(throws: (any Error).self) { try await store(gone).load() }
    }

    // MARK: Merge before write

    @Test func saveIngredientsKeepsWhatDiskGained() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let loaded = try await store.load().ingredients
        // `wtc.py` adds an ingredient to the file on disk while the app holds the older list.
        let file = folder.appending(path: "ingredients.json")
        var object = try json(file)
        var list = try #require(object["ingredients"] as? [[String: Any]])
        list.append(["id": "wtc-1", "name": "Pul biber", "category": "spice", "changed": "2026-12-01T09:00:00Z"])
        object["ingredients"] = list
        try JSONSerialization.data(withJSONObject: object).write(to: file)

        var edited = loaded
        edited.ingredients[0].name = "Kırmızı mercimek (iri)"
        edited.ingredients[0].changed = Self.now
        let saved = try await store.saveIngredients(edited)
        for result in [saved, try ModelCoding.decoder().decode(IngredientsFile.self, from: Data(contentsOf: file))] {
            #expect(result.ingredients.count == 5)
            #expect(result.ingredients.first { $0.id == Self.mercimek }?.name == "Kırmızı mercimek (iri)")
            #expect(result.ingredients.first { $0.id == "wtc-1" }?.name == "Pul biber")
        }
    }

    @Test func savePantryKeepsAnOfflineToggleFromDisk() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        var pantry = try await store.load().pantry
        // The other device checked maydanoz since the load; this one unchecks mercimek.
        let file = folder.appending(path: "pantry.json")
        var onDisk = try ModelCoding.decoder().decode(PantryFile.self, from: Data(contentsOf: file))
        onDisk.items[Self.maydanoz] = PantryEntry(present: true, changed: Self.now.addingTimeInterval(-60))
        try ModelCoding.encoder().encode(onDisk).write(to: file)
        pantry.items[Self.mercimek] = PantryEntry(present: false, changed: Self.now)
        let saved = try await store.savePantry(pantry)
        #expect(saved.items[Self.maydanoz]?.present == true)
        #expect(saved.items[Self.mercimek]?.present == false)
        #expect(try ModelCoding.decoder().decode(PantryFile.self, from: Data(contentsOf: file)) == saved)
    }

    /// Tombstones older than 90 days are dropped on write; newer ones and live entries stay.
    @Test func oldTombstonesAreDroppedOnWrite() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        var file = try await store.load().ingredients
        file.ingredients.append(Ingredient(id: "old", name: "Eski", category: .other,
                                           changed: Self.now.addingTimeInterval(-91 * 86_400), deleted: true))
        file.ingredients.append(Ingredient(id: "recent", name: "Yeni silinen", category: .other,
                                           changed: Self.now.addingTimeInterval(-10 * 86_400), deleted: true))
        let saved = try await store.saveIngredients(file)
        #expect(!saved.ingredients.contains { $0.id == "old" })
        #expect(saved.ingredients.contains { $0.id == "recent" })
        #expect(saved.ingredients.count == 5)
    }

    // MARK: Read-only files

    @Test func malformedFileIsReadOnly() async throws {
        let folder = try fixtureCopy("folder-bad"), store = store(folder)
        let file = folder.appending(path: "pantry.json"), before = try Data(contentsOf: file)
        let snapshot = try await store.load()
        #expect(snapshot.readOnly["pantry.json"] == "Bu dosya okunamadı")
        #expect(snapshot.pantry.items.isEmpty)
        await #expect(throws: FileError.notRewritable(newerVersion: false)) {
            _ = try await store.savePantry(PantryFile(items: ["x": PantryEntry(present: true, changed: Self.now)]))
        }
        #expect(try Data(contentsOf: file) == before)
    }

    @Test func newerVersionIsReadOnly() async throws {
        let folder = try fixtureCopy("folder-bad"), store = store(folder)
        let file = folder.appending(path: "ingredients.json"), before = try Data(contentsOf: file)
        let snapshot = try await store.load()
        #expect(snapshot.readOnly["ingredients.json"] == "Bu dosya daha yeni bir sürümle yazılmış")
        await #expect(throws: FileError.notRewritable(newerVersion: true)) {
            _ = try await store.saveIngredients(IngredientsFile(ingredients: [
                Ingredient(id: "x", name: "X", category: .other, changed: Self.now)]))
        }
        #expect(try Data(contentsOf: file) == before)
    }

    /// A recipe of a newer version or with an unknown type is read-only: left out of `recipes`, never written or deleted.
    @Test func badRecipesAreReadOnly() async throws {
        let folder = try fixtureCopy("folder-bad"), store = store(folder)
        let newer = folder.appending(path: "recipes/r-newer.json"), unknown = folder.appending(path: "recipes/r-unknown-type.json")
        let newerBytes = try Data(contentsOf: newer), unknownBytes = try Data(contentsOf: unknown)
        let snapshot = try await store.load()
        #expect(snapshot.readOnly["recipes/r-newer.json"] == "Bu dosya daha yeni bir sürümle yazılmış")
        #expect(snapshot.readOnly["recipes/r-unknown-type.json"] == "Bu dosya okunamadı")
        #expect(Set(snapshot.recipes.keys) == ["r-good"])
        let replacement = Recipe(id: "r-newer", name: "Üstüne", type: .soup, created: Self.now, updated: Self.now)
        await #expect(throws: FileError.notRewritable(newerVersion: true)) { try await store.saveRecipe(replacement) }
        await #expect(throws: FileError.notRewritable(newerVersion: false)) { try await store.deleteRecipe(id: "r-unknown-type") }
        #expect(try Data(contentsOf: newer) == newerBytes)
        #expect(try Data(contentsOf: unknown) == unknownBytes)
    }

    /// A file that became one this app must not rewrite after the load is refused inside the write.
    @Test func aFileThatTurnedNewerAfterTheLoadIsNotWritten() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let pantry = try await store.load().pantry
        let file = folder.appending(path: "pantry.json"), newer = Data(#"{"version":2,"items":{}}"#.utf8)
        try newer.write(to: file)
        await #expect(throws: FileError.notRewritable(newerVersion: true)) { _ = try await store.savePantry(pantry) }
        #expect(try Data(contentsOf: file) == newer)
        let recipeFile = folder.appending(path: "recipes/\(Self.corba).json")
        let recipe = try await store.load().recipes[Self.corba]
        try Data("not json".utf8).write(to: recipeFile)
        await #expect(throws: FileError.notRewritable(newerVersion: false)) { try await store.saveRecipe(try #require(recipe)) }
        await #expect(throws: FileError.notRewritable(newerVersion: false)) { try await store.deleteRecipe(id: Self.corba) }
        #expect(try Data(contentsOf: recipeFile) == Data("not json".utf8))
    }

    /// A file iCloud has not downloaded is read-only ("iCloud'dan henüz inmedi"); nothing is written beside it.
    @Test func placeholdersAreReadOnly() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        try FileManager.default.removeItem(at: folder.appending(path: "pantry.json"))
        try Data().write(to: folder.appending(path: ".pantry.json.icloud"))
        try Data().write(to: folder.appending(path: "recipes/.r-away.json.icloud"))
        let snapshot = try await store.load()
        #expect(snapshot.readOnly == ["pantry.json": "iCloud'dan henüz inmedi", "recipes/r-away.json": "iCloud'dan henüz inmedi"])
        #expect(snapshot.recipes.count == 2)
        await #expect(throws: FileError.notRewritable(newerVersion: false)) { _ = try await store.savePantry(PantryFile()) }
        await #expect(throws: FileError.notRewritable(newerVersion: false)) {
            try await store.saveRecipe(Recipe(id: "r-away", name: "X", type: .soup, created: Self.now, updated: Self.now))
        }
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "pantry.json").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "recipes/r-away.json").path))
    }

    @Test func theFileRules() throws {
        func refusal(_ text: String) -> FileError? {
            do { _ = try FolderStore.decodeChecked(PantryFile.self, from: Data(text.utf8)); return nil }
            catch { return error }
        }
        #expect(refusal(#"{"version":1,"items":{}}"#) == nil)
        #expect(refusal(#"{"version":1}"#) == nil)
        #expect(refusal(#"{"version":2,"items":{}}"#) == .notRewritable(newerVersion: true))
        for text in [#"{"version":"1"}"#, #"{"version":1.5}"#, #"{"version":0}"#, #"{"items":{}}"#, "[1]", "not json", "", "{",
                     #"{"version":1,"items":{"a":{"present":"yes"}}}"#] {
            #expect(refusal(text) == .notRewritable(newerVersion: false), "\(text)")
        }
        #expect(FolderStore.reason(.notRewritable(newerVersion: true)) == "Bu dosya daha yeni bir sürümle yazılmış")
        #expect(FolderStore.reason(.notRewritable(newerVersion: false)) == "Bu dosya okunamadı")
        #expect(FolderStore.reason(.notDownloaded) == "iCloud'dan henüz inmedi")
    }

    // MARK: Recipes and photos

    @Test func recipeRoundTripKeepsUnknownKeys() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let file = folder.appending(path: "recipes/\(Self.corba).json")
        var object = try json(file)
        object["future"] = ["rating": 5]
        var lines = try #require(object["lines"] as? [[String: Any]])
        lines[0]["amount"] = ["value": 1, "unit": "su bardağı"]
        object["lines"] = lines
        try JSONSerialization.data(withJSONObject: object).write(to: file)

        var recipe = try #require(try await store.load().recipes[Self.corba])
        recipe.name = "Süzme mercimek çorbası"
        try await store.saveRecipe(recipe)

        let written = try json(file)
        #expect(written["name"] as? String == "Süzme mercimek çorbası")
        #expect((written["future"] as? [String: Any])?["rating"] as? Int == 5)
        let writtenLines = try #require(written["lines"] as? [[String: Any]])
        #expect((writtenLines[0]["amount"] as? [String: Any])?["unit"] as? String == "su bardağı")
        #expect(written["version"] as? Int == 1)
        #expect(try await store.load().recipes[Self.corba] == recipe)
    }

    @Test func deleteRecipeRemovesFileAndImage() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        _ = try await store.load()
        let name = try await store.saveImage(Data([0xFF, 0xD8, 0xFF, 0xD9]), recipeId: Self.kofte)
        #expect(name == "\(Self.kofte).jpg")
        let image = store.imageURL(name)
        #expect(UserFolder.isSameFolder(image.deletingLastPathComponent(), folder.appending(path: "images")))
        #expect(FileManager.default.fileExists(atPath: image.path))
        try await store.deleteRecipe(id: Self.kofte)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "recipes/\(Self.kofte).json").path))
        #expect(!FileManager.default.fileExists(atPath: image.path))
        #expect(Set(try await store.load().recipes.keys) == [Self.corba])
    }

    /// A recipe's `image` field may name another recipe's photo: a delete removes only `images/<id>.jpg`.
    @Test func deleteRecipeKeepsAPhotoAnotherRecipeUses() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let snapshot = try await store.load()
        let shared = try await store.saveImage(Data([0xFF, 0xD8, 0xFF, 0xD9]), recipeId: Self.corba)
        var corba = try #require(snapshot.recipes[Self.corba]); corba.image = shared
        var kofte = try #require(snapshot.recipes[Self.kofte]); kofte.image = shared
        try await store.saveRecipe(corba); try await store.saveRecipe(kofte)
        try await store.deleteRecipe(id: Self.kofte)
        #expect(FileManager.default.fileExists(atPath: store.imageURL(shared).path))
        #expect(try await store.load().recipes[Self.corba]?.image == shared)
    }

    /// An id that is not one plain name never reaches a path outside the folder.
    @Test func idsMustBePlainNames() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        _ = try await store.load()
        for id in ["", "../x", "a/b", ".hidden", "x.conflict-2026"] {
            await #expect(throws: FileError.invalidName) {
                try await store.saveRecipe(Recipe(id: id, name: "X", type: .soup, created: Self.now, updated: Self.now))
            }
            await #expect(throws: FileError.invalidName) { try await store.deleteRecipe(id: id) }
            await #expect(throws: FileError.invalidName) { _ = try await store.saveImage(Data([1]), recipeId: id) }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.deletingLastPathComponent().path) == ["folder-basic"])
    }

    @Test func photoScaledToLongEdge() throws {
        let png = try Self.png(width: 4000, height: 3000)
        let jpeg = try PhotoScaler.jpeg(from: png)
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 1600)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 1200)
        // A small photo is not made larger.
        let small = try PhotoScaler.jpeg(from: try Self.png(width: 300, height: 400))
        let smallSource = try #require(CGImageSourceCreateWithData(small as CFData, nil))
        let smallProperties = try #require(CGImageSourceCopyPropertiesAtIndex(smallSource, 0, nil) as? [CFString: Any])
        #expect(smallProperties[kCGImagePropertyPixelWidth] as? Int == 300)
        #expect(smallProperties[kCGImagePropertyPixelHeight] as? Int == 400)
        #expect(throws: (any Error).self) { try PhotoScaler.jpeg(from: Data("not an image".utf8)) }
    }

    // MARK: Missing files

    @Test func missingFilesAreEmptyAndCreatedOnSave() async throws {
        let folder = tempDir(), store = store(folder)
        let snapshot = try await store.load()
        #expect(snapshot == StoreSnapshot())
        let pantry = PantryFile(items: ["x": PantryEntry(present: true, changed: Self.now)])
        #expect(try await store.savePantry(pantry) == pantry)
        let ingredients = IngredientsFile(ingredients: [Ingredient(id: "x", name: "X", category: .other, changed: Self.now)])
        #expect(try await store.saveIngredients(ingredients) == ingredients)
        let recipe = Recipe(id: "r1", name: "Çorba", type: .soup, created: Self.now, updated: Self.now)
        try await store.saveRecipe(recipe)
        _ = try await store.saveImage(Data([1, 2, 3]), recipeId: "r1")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
                == ["images", "ingredients.json", "pantry.json", "recipes"])
        let again = try await store.load()
        #expect(again.pantry == pantry); #expect(again.ingredients == ingredients); #expect(again.recipes == ["r1": recipe])
    }

    /// The first save creates a missing file; when a file of that name arrived after the load, nothing is written and the
    /// next save merges with it.
    @Test func aFileThatArrivedAfterTheLoadIsNotReplaced() async throws {
        let folder = tempDir(), store = store(folder)
        _ = try await store.load()
        let file = folder.appending(path: "pantry.json")
        let arrived = PantryFile(items: ["a": PantryEntry(present: true, changed: Self.now)])
        try ModelCoding.encoder().encode(arrived).write(to: file)
        let mine = PantryFile(items: ["b": PantryEntry(present: true, changed: Self.now)])
        await #expect(throws: FileError.appeared) { _ = try await store.savePantry(mine) }
        #expect(try ModelCoding.decoder().decode(PantryFile.self, from: Data(contentsOf: file)) == arrived)
        let merged = try await store.savePantry(mine)
        #expect(Set(merged.items.keys) == ["a", "b"])
    }

    /// The store writes only inside the chosen folder: a folder that is gone is not made again.
    @Test func aGoneFolderIsNeverMade() async throws {
        let folder = tempDir().appending(path: "chosen")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let store = store(folder)
        _ = try await store.load()
        try FileManager.default.removeItem(at: folder)
        await #expect(throws: (any Error).self) { _ = try await store.savePantry(PantryFile()) }
        await #expect(throws: (any Error).self) {
            try await store.saveRecipe(Recipe(id: "r1", name: "X", type: .soup, created: Self.now, updated: Self.now))
        }
        await #expect(throws: (any Error).self) { _ = try await store.saveImage(Data([1]), recipeId: "r1") }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    // MARK: Conflict decisions (the NSFileVersion plumbing needs two devices)

    private func recipeData(updated minutes: Double, lines: Int = 1, steps: Int = 1, version: Int = 1) throws -> Data {
        var recipe = Recipe(id: "r", name: "R", type: .soup,
                            lines: (0..<lines).map { IngredientLine(text: "l\($0)") }, steps: (0..<steps).map { "s\($0)" },
                            created: Self.now, updated: Self.now.addingTimeInterval(minutes * 60))
        recipe.note = nil
        var data = try ModelCoding.encoder().encode(recipe)
        if version != 1 {
            data = Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: #""version" : 1"#, with: #""version" : \#(version)"#).utf8)
        }
        return data
    }

    @Test func theNewestRecipeWinsAConflict() throws {
        #expect(FolderStore.recipeConflictPlan([try recipeData(updated: 0), try recipeData(updated: 5)]) == .settle(winner: 1))
        #expect(FolderStore.recipeConflictPlan([try recipeData(updated: 9), try recipeData(updated: 5)]) == .settle(winner: 0))
        #expect(FolderStore.recipeConflictPlan([try recipeData(updated: 1), try recipeData(updated: 9), try recipeData(updated: 3)])
                == .settle(winner: 1))
        // A tie keeps the current file.
        #expect(FolderStore.recipeConflictPlan([try recipeData(updated: 5), try recipeData(updated: 5)]) == .settle(winner: 0))
    }

    /// A version with no lines and no steps never wins over one with data, whatever the dates.
    @Test func anEmptyRecipeNeverWinsAConflict() throws {
        let empty = try recipeData(updated: 60, lines: 0, steps: 0)
        #expect(FolderStore.recipeConflictPlan([empty, try recipeData(updated: 0)]) == .settle(winner: 1))
        #expect(FolderStore.recipeConflictPlan([try recipeData(updated: 0), empty]) == .settle(winner: 0))
        #expect(FolderStore.recipeConflictPlan([try recipeData(updated: 0, lines: 0), empty]) == .settle(winner: 0))
        #expect(FolderStore.recipeConflictPlan([try recipeData(updated: 0, lines: 0, steps: 0), empty]) == .settle(winner: 1))
    }

    /// A current file this app must not rewrite, or any version of a newer `version`, leaves every version; a malformed
    /// conflict version never wins (it is saved beside the file as a backup, so nothing is lost).
    @Test func anUnreadableRecipeVersion() throws {
        let newer = try recipeData(updated: 90, version: 2)
        #expect(FolderStore.recipeConflictPlan([newer, try recipeData(updated: 0)]) == .leave)
        #expect(FolderStore.recipeConflictPlan([Data("{".utf8), try recipeData(updated: 0)]) == .leave)
        // A newer build's version is never demoted to a backup: every version is left (the file turns read-only).
        #expect(FolderStore.recipeConflictPlan([try recipeData(updated: 0), newer]) == .leave)
        #expect(FolderStore.recipeConflictPlan([try recipeData(updated: 0), try recipeData(updated: 5), newer]) == .leave)
        #expect(FolderStore.recipeConflictPlan([try recipeData(updated: 0), Data("{".utf8)]) == .settle(winner: 0))
    }

    /// Conflict versions of the entry files merge entry by entry, with old tombstones dropped; a version this app cannot
    /// read leaves every version as it is.
    @Test func entryFileVersionsMerge() throws {
        let encoder = ModelCoding.encoder(), decoder = ModelCoding.decoder()
        let current = PantryFile(items: ["a": PantryEntry(present: true, changed: Self.now),
                                         "b": PantryEntry(present: false, changed: Self.now.addingTimeInterval(-60))])
        let other = PantryFile(items: ["b": PantryEntry(present: true, changed: Self.now),
                                       "c": PantryEntry(present: true, changed: Self.now)])
        let merged = try #require(FolderStore.mergedPantry([try encoder.encode(current), try encoder.encode(other)], now: Self.now))
        let pantry = try decoder.decode(PantryFile.self, from: merged)
        #expect(pantry.items.mapValues(\.present) == ["a": true, "b": true, "c": true])
        #expect(FolderStore.mergedPantry([try encoder.encode(current), Data("{".utf8)], now: Self.now) == nil)
        #expect(FolderStore.mergedPantry([Data(#"{"version":2,"items":{}}"#.utf8), try encoder.encode(other)], now: Self.now) == nil)

        let mine = IngredientsFile(ingredients: [Ingredient(id: "x", name: "X", category: .other, changed: Self.now)])
        let theirs = IngredientsFile(ingredients: [
            Ingredient(id: "x", name: "X eski", category: .other, changed: Self.now.addingTimeInterval(-60)),
            Ingredient(id: "old", name: "Eski", category: .other, changed: Self.now.addingTimeInterval(-100 * 86_400), deleted: true),
            Ingredient(id: "y", name: "Y", category: .spice, changed: Self.now)])
        let mergedIngredients = try #require(FolderStore.mergedIngredients([try encoder.encode(mine), try encoder.encode(theirs)],
                                                                           now: Self.now))
        let file = try decoder.decode(IngredientsFile.self, from: mergedIngredients)
        // File order: category (spice before other), then name.
        #expect(file.ingredients.map(\.id) == ["y", "x"]); #expect(file.ingredients[1].name == "X")
    }

    // MARK: Conflicts through the resolver seam

    /// A resolver that gives one file one extra conflict version and does what `CoordinatedFiles` does with the plan:
    /// backups of the losers beside the file, the winner written. Every other file has no conflict.
    private func fakeResolver(for target: URL, extra: Data, now: Date) -> ConflictResolver {
        ConflictResolver(
            settle: { url, plan, now in
                guard UserFolder.isSameFolder(url, target) else { return nil }
                let versions = [(date: now, data: try Data(contentsOf: url)), (date: now, data: extra)]
                guard case .settle(let winner) = plan(versions) else { return nil }
                var backups: [URL] = []
                for (index, version) in versions.enumerated() where index != winner {
                    let backup = CoordinatedFiles.freeConflictURL(for: url, at: now)
                    try version.data.write(to: backup)
                    backups.append(backup)
                }
                if winner != 0 { try versions[winner].data.write(to: url) }
                return backups.first
            },
            merge: { url, merge in
                guard UserFolder.isSameFolder(url, target) else { return false }
                guard let merged = merge([try Data(contentsOf: url), extra]) else { return false }
                try merged.write(to: url)
                return true
            },
            conflicted: { folder in
                UserFolder.isSameFolder(folder, target.deletingLastPathComponent()) ? [target.lastPathComponent] : []
            },
            hasConflicts: { url in UserFolder.isSameFolder(url, target) })
    }

    /// Spec 7.2, "the app says so once": a recipe conflict settled by the load is reported with its backup's path.
    @Test func aSettledRecipeConflictIsReported() async throws {
        let folder = try fixtureCopy("folder-basic"), file = folder.appending(path: "recipes/\(Self.kofte).json")
        var other = try ModelCoding.decoder().decode(Recipe.self, from: Data(contentsOf: file))
        other.name = "Mercimek köftesi (öteki cihaz)"
        other.updated = Self.now
        let store = FolderStore(folder: folder, now: { Self.now },
                                resolver: fakeResolver(for: file, extra: try FolderStore.encode(other), now: Self.now))
        let snapshot = try await store.load()
        let backup = "recipes/" + CoordinatedFiles.conflictName(for: file, at: Self.now)
        #expect(snapshot.conflictBackups == [backup])
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: backup).path))
        #expect(snapshot.recipes[Self.kofte]?.name == "Mercimek köftesi (öteki cihaz)")
        #expect(snapshot.readOnly.isEmpty)
        // Reported once: the next load settles nothing more.
        let quiet = FolderStore(folder: folder, now: { Self.now })
        #expect(try await quiet.load().conflictBackups.isEmpty)
    }

    /// A conflict version written by a newer build: every version stays and the recipe is read-only.
    @Test func aNewerRecipeConflictVersionMakesTheFileReadOnly() async throws {
        let folder = try fixtureCopy("folder-basic"), file = folder.appending(path: "recipes/\(Self.kofte).json")
        let before = try Data(contentsOf: file)
        let newer = try recipeData(updated: 90, version: 2)
        let store = FolderStore(folder: folder, now: { Self.now }, resolver: fakeResolver(for: file, extra: newer, now: Self.now))
        let snapshot = try await store.load()
        #expect(snapshot.readOnly == ["recipes/\(Self.kofte).json": "Bu dosya daha yeni bir sürümle yazılmış"])
        #expect(snapshot.recipes[Self.kofte] == nil); #expect(snapshot.conflictBackups.isEmpty)
        let recipe = try ModelCoding.decoder().decode(Recipe.self, from: before)
        await #expect(throws: FileError.notRewritable(newerVersion: true)) { try await store.saveRecipe(recipe) }
        await #expect(throws: FileError.notRewritable(newerVersion: true)) { try await store.deleteRecipe(id: Self.kofte) }
        #expect(try Data(contentsOf: file) == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "recipes").path).count == 2)
    }

    /// The same for an entry file: a newer conflict version is not merged, and the file is read-only.
    @Test func aNewerEntryConflictVersionMakesTheFileReadOnly() async throws {
        let folder = try fixtureCopy("folder-basic"), file = folder.appending(path: "pantry.json")
        let before = try Data(contentsOf: file)
        let store = FolderStore(folder: folder, now: { Self.now },
                                resolver: fakeResolver(for: file, extra: Data(#"{"version":2,"items":{}}"#.utf8), now: Self.now))
        let snapshot = try await store.load()
        #expect(snapshot.readOnly == ["pantry.json": "Bu dosya daha yeni bir sürümle yazılmış"])
        await #expect(throws: FileError.notRewritable(newerVersion: true)) { _ = try await store.savePantry(PantryFile()) }
        #expect(try Data(contentsOf: file) == before)
    }

    /// An entry-file conflict version of this build is merged in by the load.
    @Test func anEntryConflictVersionIsMergedByTheLoad() async throws {
        let folder = try fixtureCopy("folder-basic"), file = folder.appending(path: "pantry.json")
        let other = PantryFile(items: [Self.maydanoz: PantryEntry(present: true, changed: Self.now)])
        let store = FolderStore(folder: folder, now: { Self.now },
                                resolver: fakeResolver(for: file, extra: try FolderStore.encode(other), now: Self.now))
        let snapshot = try await store.load()
        #expect(snapshot.pantry.items[Self.maydanoz]?.present == true)
        #expect(snapshot.pantry.items[Self.mercimek]?.present == true)
        #expect(snapshot.readOnly.isEmpty); #expect(snapshot.conflictBackups.isEmpty)
    }

    // MARK: Incremental loading

    /// The recipe of `id` in `folder` as bytes, with `edit` applied, encoded as the app writes it.
    private func editedRecipe(_ folder: URL, id: String, _ edit: (inout Recipe) -> Void) throws -> Data {
        var recipe = try ModelCoding.decoder().decode(Recipe.self,
                                                       from: Data(contentsOf: folder.appending(path: "recipes/\(id).json")))
        edit(&recipe)
        return try FolderStore.encode(recipe)
    }

    @Test func secondLoadReadsNoUnchangedRecipe() async throws {
        let store = store(try fixtureCopy("folder-basic"))
        let first = try await store.load()
        let reads = await store.recipeReads
        #expect(reads == 2)
        let second = try await store.load()
        #expect(await store.recipeReads == reads)
        #expect(second == first)
    }

    /// The other device rewrites a recipe with the same byte length: its modification date is later, so it is read again.
    @Test func editedFileIsReread() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let file = folder.appending(path: "recipes/\(Self.kofte).json")
        _ = try await store.load()
        let reads = await store.recipeReads
        let before = try Data(contentsOf: file)
        // "köftesi" → "köftesI": one byte for one byte.
        let after = Data(String(decoding: before, as: UTF8.self)
            .replacingOccurrences(of: "Mercimek köftesi", with: "Mercimek köftesI").utf8)
        #expect(after.count == before.count && after != before)
        try after.write(to: file)
        let later = try #require(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        try FileManager.default.setAttributes([.modificationDate: later.addingTimeInterval(60)], ofItemAtPath: file.path)
        let snapshot = try await store.load()
        #expect(await store.recipeReads == reads + 1)
        #expect(snapshot.recipes[Self.kofte]?.name == "Mercimek köftesI")
        #expect(snapshot.recipes[Self.corba]?.name == "Mercimek çorbası")
    }

    @Test func deletedFileDisappears() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        _ = try await store.load()
        let reads = await store.recipeReads
        try FileManager.default.removeItem(at: folder.appending(path: "recipes/\(Self.corba).json"))
        let snapshot = try await store.load()
        #expect(Set(snapshot.recipes.keys) == [Self.kofte])
        #expect(snapshot.readOnly.isEmpty)
        #expect(await store.recipeReads == reads)
        // Its file is gone from what the store knows: a file of that name that arrives now is not replaced by a save.
        let arrived = try editedRecipe(folder, id: Self.kofte) { $0.id = Self.corba; $0.name = "Öteki cihazdan" }
        try arrived.write(to: folder.appending(path: "recipes/\(Self.corba).json"))
        let recipe = Recipe(id: Self.corba, name: "Yeni", type: .soup, created: Self.now, updated: Self.now)
        await #expect(throws: FileError.appeared) { try await store.saveRecipe(recipe) }
        #expect(try Data(contentsOf: folder.appending(path: "recipes/\(Self.corba).json")) == arrived)
    }

    @Test func addedFileAppears() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        _ = try await store.load()
        let reads = await store.recipeReads
        let added = "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e03"
        try editedRecipe(folder, id: Self.corba) { $0.id = added; $0.name = "Yayla çorbası" }
            .write(to: folder.appending(path: "recipes/\(added).json"))
        let snapshot = try await store.load()
        #expect(snapshot.recipes.count == 3)
        #expect(snapshot.recipes[added]?.name == "Yayla çorbası")
        #expect(await store.recipeReads == reads + 1)
    }

    /// A malformed recipe, a newer one and one whose id is not its file name stay read-only on the second load, which
    /// does not read them again.
    @Test func readOnlyStaysReadOnlyWhenUnchanged() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        try Data("not json".utf8).write(to: folder.appending(path: "recipes/r-bad.json"))
        try recipeData(updated: 0, version: 2).write(to: folder.appending(path: "recipes/r-newer.json"))
        try recipeData(updated: 0).write(to: folder.appending(path: "recipes/r-other.json"))
        let expected = ["recipes/r-bad.json": ReadOnlyReason.unreadable, "recipes/r-newer.json": ReadOnlyReason.newerVersion,
                        "recipes/r-other.json": ReadOnlyReason.unreadable]
        let first = try await store.load()
        #expect(first.readOnly == expected)
        let reads = await store.recipeReads
        let second = try await store.load()
        #expect(second.readOnly == expected)
        #expect(Set(second.recipes.keys) == [Self.corba, Self.kofte])
        #expect(await store.recipeReads == reads)
        await #expect(throws: FileError.notRewritable(newerVersion: false)) { try await store.deleteRecipe(id: "r-bad") }
        await #expect(throws: FileError.notRewritable(newerVersion: true)) { try await store.deleteRecipe(id: "r-newer") }
        #expect(try Data(contentsOf: folder.appending(path: "recipes/r-bad.json")) == Data("not json".utf8))
    }

    /// A resolver over `fakeResolver(for: file, …)` whose conflict is on only while `calls.isOn`, and which records
    /// every folder listing and every settle.
    private func switchedResolver(for file: URL, extra: Data, calls: ResolverCalls) -> ConflictResolver {
        let base = fakeResolver(for: file, extra: extra, now: Self.now)
        return ConflictResolver(
            settle: { url, plan, now in calls.settled(url.lastPathComponent); return try base.settle(url, plan, now) },
            merge: base.merge,
            conflicted: { folder in calls.listed(); return calls.isOn ? base.conflicted(folder) : [] },
            hasConflicts: { url in calls.isOn && base.hasConflicts(url) })
    }

    /// A recipe that gains an iCloud conflict between two loads, its file unchanged here: the cache keeps it inside the
    /// 60 s window (no listing); the first load after the window lists the folder, and the flagged set, not the cache,
    /// decides. It is settled, and the backup is reported.
    @Test func conflictedUnchangedFileIsSettled() async throws {
        let folder = try fixtureCopy("folder-basic"), file = folder.appending(path: "recipes/\(Self.kofte).json")
        let extra = try editedRecipe(folder, id: Self.kofte) { $0.name = "Mercimek köftesi (öteki cihaz)"; $0.updated = Self.now }
        let calls = ResolverCalls(), clock = TestClock(Self.now)
        let store = FolderStore(folder: folder, now: clock.now,
                                resolver: switchedResolver(for: file, extra: extra, calls: calls))
        let first = try await store.load()
        #expect(first.conflictBackups.isEmpty)
        #expect(calls.settledNames.isEmpty)
        #expect(calls.listings == 1)
        calls.isOn = true
        clock.advance(59)
        let inside = try await store.load()
        #expect(calls.listings == 1)
        #expect(calls.settledNames.isEmpty)
        #expect(inside.recipes[Self.kofte]?.name == "Mercimek köftesi")
        clock.advance(1)
        let after = try await store.load()
        #expect(calls.listings == 2)
        #expect(calls.settledNames == [file.lastPathComponent])
        let backup = "recipes/" + CoordinatedFiles.conflictName(for: file, at: clock.now())
        #expect(after.conflictBackups == [backup])
        #expect(after.recipes[Self.kofte]?.name == "Mercimek köftesi (öteki cihaz)")
        #expect(after.readOnly.isEmpty)
    }

    /// A conflict listing that fails (nil) does not start the 60 s window: the next load lists again, and on the
    /// load that failed a changed file got its own check (it is settled there, as inside the window).
    @Test func failedConflictListingDoesNotStartTheWindow() async throws {
        let folder = try fixtureCopy("folder-basic"), file = folder.appending(path: "recipes/\(Self.kofte).json")
        let extra = try editedRecipe(folder, id: Self.kofte) { $0.name = "Öteki cihaz"; $0.updated = Self.now }
        let calls = ResolverCalls(), clock = TestClock(Self.now)
        let base = switchedResolver(for: file, extra: extra, calls: calls)
        let failing = ConflictResolver(
            settle: base.settle, merge: base.merge,
            conflicted: { folder in _ = base.conflicted(folder); return nil },
            hasConflicts: base.hasConflicts)
        let store = FolderStore(folder: folder, now: clock.now, resolver: failing)
        _ = try await store.load()
        #expect(calls.listings == 1)
        // The file changes and gains a conflict; the listing fails again: the file is checked on its own.
        try editedRecipe(folder, id: Self.kofte) { $0.note = "Bu cihazda değişti" }.write(to: file)
        calls.isOn = true
        clock.advance(1)
        let snapshot = try await store.load()
        #expect(calls.listings == 2)
        #expect(calls.settledNames == [file.lastPathComponent])
        #expect(snapshot.recipes[Self.kofte]?.name == "Öteki cihaz")
    }

    /// Inside the 60 s window a file that changed is checked for conflicts on its own: settled before it is read, the
    /// backup reported, and not cached (the next load reads it again).
    @Test func changedConflictedFileInsideWindowIsSettled() async throws {
        let folder = try fixtureCopy("folder-basic"), file = folder.appending(path: "recipes/\(Self.kofte).json")
        let extra = try editedRecipe(folder, id: Self.kofte) { $0.name = "Öteki cihaz"; $0.updated = Self.now }
        let calls = ResolverCalls(), clock = TestClock(Self.now)
        let store = FolderStore(folder: folder, now: clock.now,
                                resolver: switchedResolver(for: file, extra: extra, calls: calls))
        _ = try await store.load()
        try editedRecipe(folder, id: Self.kofte) { $0.note = "Bu cihazda değişti" }.write(to: file)
        calls.isOn = true
        clock.advance(10)
        let reads = await store.recipeReads
        let snapshot = try await store.load()
        #expect(calls.listings == 1)
        #expect(calls.settledNames == [file.lastPathComponent])
        #expect(snapshot.conflictBackups == ["recipes/" + CoordinatedFiles.conflictName(for: file, at: clock.now())])
        #expect(snapshot.recipes[Self.kofte]?.name == "Öteki cihaz")
        #expect(await store.recipeReads == reads + 1)
        calls.isOn = false
        clock.advance(10)
        _ = try await store.load()
        #expect(await store.recipeReads == reads + 2)
    }

    /// The other device's clock is behind: a rewrite with an earlier modification date and the same size is read again.
    @Test func earlierDateIsReread() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let file = folder.appending(path: "recipes/\(Self.kofte).json")
        _ = try await store.load()
        let reads = await store.recipeReads
        let before = try Data(contentsOf: file)
        let after = Data(String(decoding: before, as: UTF8.self)
            .replacingOccurrences(of: "Mercimek köftesi", with: "Mercimek köftesI").utf8)
        try after.write(to: file)
        let date = try #require(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        try FileManager.default.setAttributes([.modificationDate: date.addingTimeInterval(-3600)], ofItemAtPath: file.path)
        let snapshot = try await store.load()
        #expect(await store.recipeReads == reads + 1)
        #expect(snapshot.recipes[Self.kofte]?.name == "Mercimek köftesI")
    }

    /// A recipe iCloud evicts (a dataless file under its real name, the iPhone's usual form): read-only, left out of
    /// `recipes`, not read, dropped from the cache, and no batch read while it is away (an added file is read alone).
    @Test func datalessFileIsNotRead() async throws {
        let folder = try fixtureCopy("folder-basic"), marks = CloudOnlyMarks()
        let store = FolderStore(folder: folder, now: { Self.now }, resolver: .files, listing: { url in
            ICloudFiles.entries(of: url).map { entry in
                FolderEntry(name: entry.name, modified: entry.modified, size: entry.size,
                            cloudOnly: marks.check(url.appending(path: entry.name)))
            }
        })
        _ = try await store.load()
        let reads = await store.recipeReads, batches = await store.batchReads
        #expect(batches == 1)
        marks.set(["\(Self.corba).json"])
        let added = "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e03"
        try editedRecipe(folder, id: Self.kofte) { $0.id = added }.write(to: folder.appending(path: "recipes/\(added).json"))
        let snapshot = try await store.load()
        #expect(snapshot.readOnly == ["recipes/\(Self.corba).json": ReadOnlyReason.notDownloaded])
        #expect(Set(snapshot.recipes.keys) == [Self.kofte, added])
        #expect(await store.recipeReads == reads + 1)
        #expect(await store.batchReads == batches)
        await #expect(throws: FileError.notRewritable(newerVersion: false)) { try await store.deleteRecipe(id: Self.corba) }
        // It arrives with the same date and size: it left the cache, so it is read again.
        marks.set([])
        let back = try await store.load()
        #expect(back.recipes[Self.corba]?.name == "Mercimek çorbası")
        #expect(back.readOnly.isEmpty)
        #expect(await store.recipeReads == reads + 2)
    }

    /// A placeholder that appears between two loads is read-only, left out of `recipes`, and never read; the unchanged
    /// recipe is not read again, the added one is.
    @Test func cloudOnlyIsNotRead() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        _ = try await store.load()
        let reads = await store.recipeReads
        try FileManager.default.removeItem(at: folder.appending(path: "recipes/\(Self.corba).json"))
        try Data().write(to: folder.appending(path: "recipes/.\(Self.corba).json.icloud"))
        // A recipe added in the same load is still read (each file alone while a recipe is away).
        let added = "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e03"
        try editedRecipe(folder, id: Self.kofte) { $0.id = added }.write(to: folder.appending(path: "recipes/\(added).json"))
        let snapshot = try await store.load()
        #expect(snapshot.readOnly == ["recipes/\(Self.corba).json": ReadOnlyReason.notDownloaded])
        #expect(Set(snapshot.recipes.keys) == [Self.kofte, added])
        #expect(await store.recipeReads == reads + 1)
        await #expect(throws: FileError.notRewritable(newerVersion: false)) {
            try await store.saveRecipe(Recipe(id: Self.corba, name: "X", type: .soup, created: Self.now, updated: Self.now))
        }
    }

    // MARK: Changes

    @Test(.timeLimit(.minutes(1))) func changesReportRelativePaths() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let stream = store.changes()
        try await Task.sleep(for: .milliseconds(200))
        try CoordinatedFiles.write(Data("{}".utf8), to: folder.appending(path: "recipes/new.json"))
        try CoordinatedFiles.write(Data("{}".utf8), to: folder.appending(path: "pantry.json"))
        var seen: Set<String> = []
        for await path in stream {
            seen.insert(path)
            if seen.isSuperset(of: ["recipes/new.json", "pantry.json"]) { break }
        }
        #expect(seen == ["recipes/new.json", "pantry.json"])
    }

    /// Contract with `scripts/wtc.py`: `Fixtures/wtc-output` holds what `wtc.py add-recipe --create-ingredients` wrote
    /// from `input.json` (nutrition, source, an unlinked line, a new ingredient). The app must read all of it, and no
    /// file may be read-only.
    @Test func readsWhatWtcPyWrote() async throws {
        let folder = try fixtureCopy("wtc-output"), store = store(folder)
        let snapshot = try await store.load()
        #expect(snapshot.readOnly.isEmpty, "\(snapshot.readOnly)")
        let recipe = try #require(snapshot.recipes["9b8c7d6e-1a2b-4c3d-8e4f-5a6b7c8d9e01"])
        #expect(recipe.name == "Fırın mücver")
        #expect(recipe.type == .main)
        #expect(recipe.servings == 4 && recipe.minutes == 45)
        #expect(recipe.nutrition?.kcal == 210.5 && recipe.nutrition?.fat == 11.5)
        #expect(recipe.source?.kind == .book && recipe.source?.text == "Kitap, s. 84")
        #expect(recipe.lines.count == 3)
        #expect(recipe.lines[2].ingredientId == nil)
        // Milliseconds in the stamps (wtc.py writes them) decode to a real date.
        #expect(recipe.created > Date(timeIntervalSince1970: 1_700_000_000))
        let kabak = try #require(snapshot.ingredients.ingredients.first { $0.name == "Kabak" })
        #expect(kabak.category == .vegetable)
        #expect(recipe.lines[1].ingredientId == kabak.id)
        #expect(snapshot.ingredients.ingredients.count == 5)
        // And the app can write them back.
        _ = try await store.saveIngredients(snapshot.ingredients)
        try await store.saveRecipe(recipe)
    }

    /// A photo written into `images/` (by this Mac, by another device through iCloud, or late) is reported by its path.
    @Test(.timeLimit(.minutes(1))) func changesReportAPhoto() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let stream = store.changes()
        try await Task.sleep(for: .milliseconds(200))
        _ = try await store.saveImage(Data([1, 2, 3]), recipeId: "r1")
        var seen: Set<String> = []
        for await path in stream {
            seen.insert(path)
            if seen.contains("images/r1.jpg") { break }
        }
        #expect(seen.contains("images/r1.jpg"))
    }

    @Test func ingredientsAreWrittenInAStableOrder() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let loaded = try await store.load().ingredients
        let file = folder.appending(path: "ingredients.json")
        _ = try await store.saveIngredients(loaded)
        let first = try Data(contentsOf: file)
        var shuffled = loaded
        shuffled.ingredients.reverse()
        _ = try await store.saveIngredients(shuffled)
        let second = try Data(contentsOf: file)
        #expect(first == second)
        let decoded = try ModelCoding.decoder().decode(IngredientsFile.self, from: second)
        #expect(decoded.ingredients.map(\.id) == [Self.mercimek, Self.bulgur, Self.maydanoz, Self.tazeSogan])
    }

    // MARK: Shopping list

    @Test func missingShoppingFileIsEmptyAndCreatedOnSave() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let file = folder.appending(path: "shopping.json")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let snapshot = try await store.load()
        #expect(snapshot.shopping == ShoppingFile()); #expect(snapshot.readOnly.isEmpty)
        let shopping = ShoppingFile(items: [
            ShoppingItem(id: Self.maydanoz, ingredientId: Self.maydanoz, text: "Maydanoz", recipeIds: [Self.kofte],
                         changed: Self.now),
            ShoppingItem(id: "free-1", text: "Peçete", changed: Self.now)])
        #expect(try await store.saveShopping(shopping) == shopping)
        #expect(try ModelCoding.decoder().decode(ShoppingFile.self, from: Data(contentsOf: file)) == shopping)
        #expect(try json(file)["version"] as? Int == 1)
        #expect(try await store.load().shopping == shopping)

        // The first save creates the file; one that arrived after the load is not replaced, the next save merges with it.
        let other = tempDir(), late = FolderStore(folder: other, now: { Self.now })
        _ = try await late.load()
        let arrived = ShoppingFile(items: [ShoppingItem(id: "a", text: "A", changed: Self.now)])
        try FolderStore.encode(arrived).write(to: other.appending(path: "shopping.json"))
        let mine = ShoppingFile(items: [ShoppingItem(id: "b", text: "B", changed: Self.now)])
        await #expect(throws: FileError.appeared) { _ = try await late.saveShopping(mine) }
        #expect(try ModelCoding.decoder().decode(ShoppingFile.self, from: Data(contentsOf: other.appending(path: "shopping.json")))
                == arrived)
        #expect(try await late.saveShopping(mine).items.map(\.id) == ["b", "a"])
    }

    @Test func saveShoppingKeepsWhatDiskGained() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let file = folder.appending(path: "shopping.json")
        let start = ShoppingFile(items: [
            ShoppingItem(id: Self.maydanoz, ingredientId: Self.maydanoz, text: "Maydanoz", recipeIds: [Self.kofte],
                         changed: Self.now.addingTimeInterval(-600)),
            ShoppingItem(id: Self.tazeSogan, ingredientId: Self.tazeSogan, text: "Taze soğan",
                         changed: Self.now.addingTimeInterval(-600))])
        try FolderStore.encode(start).write(to: file)
        var shopping = try await store.load().shopping
        #expect(shopping == start)
        // The other device added a free item and checked taze soğan since the load; this one checks maydanoz.
        var onDisk = start
        onDisk.items[1].removed = true; onDisk.items[1].changed = Self.now.addingTimeInterval(-60)
        onDisk.items.append(ShoppingItem(id: "free-1", text: "Peçete", changed: Self.now.addingTimeInterval(-60)))
        try FolderStore.encode(onDisk).write(to: file)
        shopping.items[0].removed = true; shopping.items[0].changed = Self.now

        let saved = try await store.saveShopping(shopping)
        #expect(saved.items.map(\.id) == [Self.maydanoz, Self.tazeSogan, "free-1"])
        #expect(saved.items.map(\.removed) == [true, true, false])
        #expect(try ModelCoding.decoder().decode(ShoppingFile.self, from: Data(contentsOf: file)) == saved)
    }

    /// Malformed JSON, a newer `version` and a missing `version` make `shopping.json` read-only: a save writes nothing.
    @Test func malformedShoppingIsReadOnly() async throws {
        let cases: [(String, String, Bool)] = [
            ("{\"version\":1,\"items\":[{\"id\":", "Bu dosya okunamadı", false),
            (#"{"version":2,"items":[]}"#, "Bu dosya daha yeni bir sürümle yazılmış", true),
            (#"{"items":[]}"#, "Bu dosya okunamadı", false),
            (#"{"version":1,"items":[{"id":"x"}]}"#, "Bu dosya okunamadı", false)]
        for (text, reason, newer) in cases {
            let folder = try fixtureCopy("folder-basic"), store = store(folder)
            let file = folder.appending(path: "shopping.json"), before = Data(text.utf8)
            try before.write(to: file)
            let snapshot = try await store.load()
            #expect(snapshot.readOnly == ["shopping.json": reason], "\(text)")
            #expect(snapshot.shopping == ShoppingFile())
            await #expect(throws: FileError.notRewritable(newerVersion: newer)) {
                _ = try await store.saveShopping(ShoppingFile(items: [ShoppingItem(id: "x", text: "X", changed: Self.now)]))
            }
            #expect(try Data(contentsOf: file) == before, "\(text)")
        }

        // Not downloaded yet: read-only, nothing written beside the placeholder.
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        try Data().write(to: folder.appending(path: ".shopping.json.icloud"))
        #expect(try await store.load().readOnly == ["shopping.json": "iCloud'dan henüz inmedi"])
        await #expect(throws: FileError.notRewritable(newerVersion: false)) { _ = try await store.saveShopping(ShoppingFile()) }
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "shopping.json").path))

        // A conflict version of a newer `version`: every version stays and the file is read-only.
        let conflicted = try fixtureCopy("folder-basic"), file = conflicted.appending(path: "shopping.json")
        try FolderStore.encode(ShoppingFile(items: [ShoppingItem(id: "a", text: "A", changed: Self.now)])).write(to: file)
        let before = try Data(contentsOf: file)
        let newer = FolderStore(folder: conflicted, now: { Self.now },
                                resolver: fakeResolver(for: file, extra: Data(#"{"version":2,"items":[]}"#.utf8), now: Self.now))
        #expect(try await newer.load().readOnly == ["shopping.json": "Bu dosya daha yeni bir sürümle yazılmış"])
        await #expect(throws: FileError.notRewritable(newerVersion: true)) { _ = try await newer.saveShopping(ShoppingFile()) }
        #expect(try Data(contentsOf: file) == before)
    }

    /// Removed items older than 90 days are dropped on write and when conflict versions merge; newer ones and live items
    /// stay, in the merged order.
    @Test func shoppingTombstonesPrunedAfter90Days() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        _ = try await store.load()
        let file = ShoppingFile(items: [
            ShoppingItem(id: "live", text: "Canlı", changed: Self.now.addingTimeInterval(-200 * 86_400)),
            ShoppingItem(id: "old", text: "Eski", changed: Self.now.addingTimeInterval(-91 * 86_400), removed: true),
            ShoppingItem(id: "recent", text: "Yeni", changed: Self.now.addingTimeInterval(-10 * 86_400), removed: true)])
        let saved = try await store.saveShopping(file)
        #expect(saved.items.map(\.id) == ["live", "recent"])
        let onDisk = try ModelCoding.decoder().decode(ShoppingFile.self,
                                                      from: Data(contentsOf: folder.appending(path: "shopping.json")))
        #expect(onDisk == saved)

        let encoder = ModelCoding.encoder(), decoder = ModelCoding.decoder()
        let theirs = ShoppingFile(items: [
            ShoppingItem(id: "new", text: "Öteki cihaz", changed: Self.now),
            ShoppingItem(id: "live", text: "Canlı", changed: Self.now, removed: true)])
        let merged = try #require(FolderStore.mergedShopping([try encoder.encode(file), try encoder.encode(theirs)], now: Self.now))
        let result = try decoder.decode(ShoppingFile.self, from: merged)
        #expect(result.items.map(\.id) == ["live", "recent", "new"]); #expect(result.items[0].removed)
        #expect(FolderStore.mergedShopping([try encoder.encode(file), Data("{".utf8)], now: Self.now) == nil)
        #expect(FolderStore.mergedShopping([Data(#"{"version":2,"items":[]}"#.utf8), try encoder.encode(theirs)],
                                           now: Self.now) == nil)

        // The load merges a conflict version of this build in.
        let path = folder.appending(path: "shopping.json")
        let loading = FolderStore(folder: folder, now: { Self.now },
                                  resolver: fakeResolver(for: path, extra: try FolderStore.encode(theirs), now: Self.now))
        let loaded = try await loading.load()
        #expect(loaded.shopping.items.map(\.id) == ["live", "recent", "new"]); #expect(loaded.readOnly.isEmpty)
    }

    @Test func shoppingRoundTripKeepsUnknownKeys() async throws {
        let folder = try fixtureCopy("folder-basic"), store = store(folder)
        let file = folder.appending(path: "shopping.json")
        let text = #"""
        {"version": 1, "future": {"sort": "aisle"}, "items": [
          {"id": "free-1", "text": "Peçete", "recipeIds": [], "changed": "2026-11-30T10:00:00Z", "store": "Migros"}]}
        """#
        try Data(text.utf8).write(to: file)
        var shopping = try await store.load().shopping
        #expect(shopping.items.map(\.text) == ["Peçete"])
        shopping.items[0].text = "Kağıt peçete"; shopping.items[0].changed = Self.now
        _ = try await store.saveShopping(shopping)

        let written = try json(file)
        #expect(written["version"] as? Int == 1)
        #expect((written["future"] as? [String: Any])?["sort"] as? String == "aisle")
        let items = try #require(written["items"] as? [[String: Any]])
        #expect(items[0]["text"] as? String == "Kağıt peçete")
        #expect(items[0]["store"] as? String == "Migros")
        #expect(items[0]["removed"] == nil)
        #expect(try await store.load().shopping == shopping)
    }

    static func png(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.8, green: 0.3, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}

/// What a test resolver was asked, and whether its conflict flag is on.
final class ResolverCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    private var names: [String] = []

    var isOn: Bool {
        get { lock.withLock { on } }
        set { lock.withLock { on = newValue } }
    }

    var settledNames: [String] { lock.withLock { names } }

    func settled(_ name: String) { lock.withLock { names.append(name) } }

    private var listingCount = 0
    var listings: Int { lock.withLock { listingCount } }
    func listed() { lock.withLock { listingCount += 1 } }
}

/// A clock a test moves by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date

    init(_ date: Date) { self.date = date }

    func advance(_ seconds: TimeInterval) { lock.withLock { date = date.addingTimeInterval(seconds) } }

    var now: @Sendable () -> Date { { [self] in lock.withLock { date } } }
}
