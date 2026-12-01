import Foundation
import Testing
@testable import WhatToCook

/// One stdout line per step, prefix `wtc: `, ids, counts and durations only: no path, name or file content fits a line.
struct StepLogTests {
    private static func isAllowed(_ line: String) -> Bool {
        line.wholeMatch(of: /^wtc: [a-z-]+( [a-z-]+=[A-Za-z0-9.:-]+)*$/) != nil
    }

    private static let samples: [StepLogEvent] = [
        .launch,
        .folderRead(files: 3, recipes: 6, ms: 120),
        .folderMissing,
        .fileNotDownloaded(.shopping),
        .fileNotDownloaded(.recipe),
        .fileArrived(.ingredients),
        .fileArrived(.pantry),
        .fileArrived(.image),
        .backgroundSaveStart,
        .backgroundSaveExpired,
        .backgroundSaveEnd(ms: 120),
        .background,
        .resume,
    ]

    /// Exhaustive switch: a new case does not compile until it is listed here (and should get a sample above).
    private static func sampleCovers(_ event: StepLogEvent) -> Bool {
        switch event {
        case .launch, .folderRead, .folderMissing, .fileNotDownloaded, .fileArrived, .backgroundSaveStart,
             .backgroundSaveExpired, .backgroundSaveEnd, .background, .resume:
            true
        }
    }

    @Test func everyLineHasThePrefixAndAllowedTokensOnly() {
        for event in Self.samples {
            _ = Self.sampleCovers(event)
            let line = StepLog.line(event)
            #expect(line.hasPrefix("wtc: "), "\(line)")
            #expect(Self.isAllowed(line), "\(line)")
            #expect(!line.contains("/"), "\(line)")
        }
    }

    @Test func theLinesSayTheirSteps() {
        #expect(StepLog.line(.folderRead(files: 3, recipes: 6, ms: 120)) == "wtc: folder-read files=3 recipes=6 ms=120")
        #expect(StepLog.line(.fileNotDownloaded(.shopping)) == "wtc: file-not-downloaded file=shopping")
        #expect(StepLog.line(.fileArrived(.recipe)) == "wtc: file-arrived file=recipe")
        #expect(StepLog.line(.backgroundSaveEnd(ms: 120)) == "wtc: background-save-end ms=120")
        #expect(StepLog.line(.launch) == "wtc: launch")
        #expect(StepLog.line(.resume) == "wtc: resume")
    }

    @Test func aCountIsNeverNegative() {
        #expect(StepLog.line(.folderRead(files: -1, recipes: -5, ms: -7)) == "wtc: folder-read files=0 recipes=0 ms=0")
        #expect(StepLog.line(.backgroundSaveEnd(ms: -3)) == "wtc: background-save-end ms=0")
    }

    @Test func aFileOfTheFolderIsNamedByItsKind() {
        #expect(StepLogFile(path: "ingredients.json") == .ingredients)
        #expect(StepLogFile(path: "pantry.json") == .pantry)
        #expect(StepLogFile(path: "shopping.json") == .shopping)
        #expect(StepLogFile(path: "recipes/abc.json") == .recipe)
        #expect(StepLogFile(path: "images/abc.jpg") == .image)
        #expect(StepLogFile(path: "notes.txt") == nil)
    }

    @Test func aWriteToAClosedPipeDoesNotCrash() throws {
        let pipe = Pipe()
        try pipe.fileHandleForReading.close()
        StepLog.write(StepLog.line(.resume), to: pipe.fileHandleForWriting)
        StepLog.write(StepLog.line(.resume), to: pipe.fileHandleForWriting)
    }

    @Test func aWriteToAClosedHandleDoesNotCrash() throws {
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting
        try writer.close()
        StepLog.write(StepLog.line(.resume), to: writer)
    }

    @Test func onlyTheIPhonePrints() {
        #if os(iOS)
        #expect(StepLog.prints)
        #else
        #expect(!StepLog.prints)
        #endif
    }
}
