import Foundation
import Testing
@testable import WhatToCook

/// The iPhone asks iCloud for every known file of the folder that is only in the cloud.
struct ICloudFilesTests {
    @Test func onlyKnownPlaceholdersAreAsked() {
        let names = [".ingredients.json.icloud", ".pantry.json.icloud", ".notes.txt.icloud", "pantry.json",
                     ".shopping-old.json.icloud", "pantry.json.icloud", ".icloud"]
        #expect(ICloudFiles.placeholders(in: names, isKnown: ICloudFiles.isKnownInFolder) == ["ingredients.json", "pantry.json"])
        let recipes = [".6f1c.json.icloud", ".6f1c.conflict-2026-11-12-101500.json.icloud", ".a.jpg.icloud", "7a2b.json"]
        #expect(ICloudFiles.placeholders(in: recipes, isKnown: ICloudFiles.isKnownInRecipes) == ["6f1c.json"])
    }

    @Test func theKnownNamesAreTheEntryFiles() {
        #expect(ICloudFiles.known == ["ingredients.json", "pantry.json", "shopping.json"])
    }

    @Test func aRequestAsksEachPlaceholderOnceByItsRealURL() throws {
        let dir = tempDir()
        for name in [".ingredients.json.icloud", ".pantry.json.icloud", ".notes.txt.icloud"] {
            try Data().write(to: dir.appending(path: name))
        }
        var asked: [URL] = []
        let names = ICloudFiles.request(folder: dir, names: ICloudFiles.listing(of: dir),
                                        isKnown: ICloudFiles.isKnownInFolder) { asked.append($0) }
        #expect(names.sorted() == ["ingredients.json", "pantry.json"])
        #expect(asked.map(\.lastPathComponent).sorted() == ["ingredients.json", "pantry.json"])
        #expect(asked.allSatisfy { $0.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL })
    }

    @Test func aFolderThatCannotBeListedAsksNothing() {
        var asked: [URL] = []
        let gone = tempDir().appending(path: "gone")
        let names = ICloudFiles.request(folder: gone, names: ICloudFiles.listing(of: gone),
                                        isKnown: ICloudFiles.isKnownInFolder) { asked.append($0) }
        #expect(names.isEmpty); #expect(asked.isEmpty)
    }

    /// A known file iCloud keeps under its real name with no content on the device is asked for like a placeholder; an
    /// unknown name is not, and each name is asked once, in listing order.
    @Test func aCloudOnlyKnownFileIsAskedFor() {
        let dir = tempDir()
        var asked: [String] = []
        let names = ICloudFiles.request(folder: dir, names: ["pantry.json", ".ingredients.json.icloud", "notes.txt"],
                                        isKnown: ICloudFiles.isKnownInFolder,
                                        download: { asked.append($0.lastPathComponent) },
                                        cloudOnly: { $0.lastPathComponent == "pantry.json" || $0.lastPathComponent == "notes.txt" })
        #expect(names == ["pantry.json", "ingredients.json"])
        #expect(asked == ["pantry.json", "ingredients.json"])
    }

    #if os(macOS)
    /// The Mac's iCloud Drive downloads by itself: its check never says cloud-only.
    @Test func theMacNeverSaysCloudOnly() throws {
        let file = tempDir().appending(path: "pantry.json")
        try Data("{}".utf8).write(to: file)
        #expect(!ICloudFiles.isCloudOnly(file))
        #expect(!ICloudFiles.isCloudOnly(tempDir().appending(path: "gone.json")))
    }
    #endif
}
