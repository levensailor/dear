import XCTest

final class RecipeFormatTests: XCTestCase {
    private func paprika() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "import-fixtures", withExtension: "json"))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return try XCTUnwrap(root["paprika"] as? [String: Any])
    }

    private func choice(_ value: Any?) -> RecipeFormat.PhotoChoice? {
        guard let row = value as? [String: Any] else { return nil }
        switch row["source"] as? String {
        case "photos": return .photos(name: row["name"] as? String ?? "", data: "")
        case "thumbnail": return .thumbnail(name: row["name"] as? String ?? "", data: "")
        default: return .url(row["url"] as? String ?? "")
        }
    }

    /// The photo choice without its data, which the fixture leaves out.
    private func shape(_ value: RecipeFormat.PhotoChoice?) -> RecipeFormat.PhotoChoice? {
        switch value {
        case .photos(let name, _): .photos(name: name, data: "")
        case .thumbnail(let name, _): .thumbnail(name: name, data: "")
        case .url(let url): .url(url)
        case nil: nil
        }
    }

    func testRecipesMatchTheWeb() throws {
        let rows = try XCTUnwrap(paprika()["recipes"] as? [[String: Any]])
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            let name = row["case"] as? String ?? ""
            let recipe = try XCTUnwrap(RecipeFormat.parse(row["json"] ?? NSNull()), name)
            XCTAssertEqual(shape(RecipeFormat.photo(recipe)), choice(row["photo"]), "\(name) photo")
            let target = row["photoTarget"] as? String
            XCTAssertEqual(RecipeFormat.markdown(recipe, photo: target.map(RecipeFormat.photoLine)), row["markdown"] as? String, name)
            XCTAssertEqual(RecipeFormat.createdParts(recipe.created), row["created"] as? [Int], "\(name) created")
        }
    }

    func testMarkersAndCardPhotos() throws {
        let f = try paprika()
        for row in try XCTUnwrap(f["markers"] as? [[String: Any]]) {
            let body = row["body"] as? String ?? ""
            let expected = (row["uid"] as? String).map { RecipeFormat.Marker(uid: $0, hash: row["hash"] as? String ?? "") }
            XCTAssertEqual(RecipeFormat.marker(in: body), expected, body)
        }
        let first = try XCTUnwrap((f["recipes"] as? [[String: Any]])?.first)
        XCTAssertEqual(RecipeFormat.photoTarget(first["markdown"] as? String ?? ""), first["photoTarget"] as? String)
        XCTAssertNil(RecipeFormat.photoTarget("# Chowder\n"))
    }

    func testGzipAndPlainRecipeFiles() throws {
        let gz = try XCTUnwrap(paprika()["gzip"] as? [String: Any])
        let data = try XCTUnwrap(Data(base64Encoded: gz["base64"] as? String ?? ""))
        let zipped = try XCTUnwrap(RecipeFormat.recipe(from: data))
        XCTAssertEqual(RecipeFormat.markdown(zipped), gz["markdown"] as? String)
        let plain = try XCTUnwrap(RecipeFormat.recipe(from: Data(#"{"uid":"GZ-1","hash":"abc","name":"Tiny"}"#.utf8)))
        XCTAssertEqual(RecipeFormat.markdown(plain), gz["markdown"] as? String)
        XCTAssertNil(RecipeFormat.recipe(from: Data("not json".utf8)))
    }

    func testCreatedIsLocalTimeAndFoldersNeedTheIntegration() {
        let date = RecipeFormat.created("2022-12-13 22:50:50")
        XCTAssertEqual(date, Calendar.current.date(from: DateComponents(year: 2022, month: 12, day: 13, hour: 22, minute: 50, second: 50)))
        XCTAssertNil(RecipeFormat.created(""))
        XCTAssertTrue(RecipeFormat.isRoot("Recipes"))
        XCTAssertTrue(RecipeFormat.isRoot("Recipes 2"))
        XCTAssertFalse(RecipeFormat.isRoot("Recipes Old"))
        XCTAssertEqual(RecipeFormat.blank("Soup"), "# Soup\n\n## Ingredients\n- \n\n## Instructions\n1. \n")
    }

    private func entry(_ value: Any?) -> RecipeFormat.StoreEntry? {
        guard let row = value as? [String: Any], let note = UUID(uuidString: row["note"] as? String ?? "") else { return nil }
        return RecipeFormat.StoreEntry(uid: row["uid"] as? String ?? "", hash: row["hash"] as? String ?? "", note: note, checked: row["checked"] as? Bool ?? false)
    }

    private func noteTexts(_ value: Any?) throws -> [RecipeFormat.NoteText] {
        try XCTUnwrap(value as? [[String: Any]]).map {
            RecipeFormat.NoteText(id: try XCTUnwrap(UUID(uuidString: $0["id"] as? String ?? "")), body: $0["body"] as? String ?? "")
        }
    }

    private func photo(_ value: Any?) -> RecipeFormat.PlaceholderPhoto? {
        guard let row = value as? [String: Any] else { return nil }
        return RecipeFormat.PlaceholderPhoto(url: row["url"] as? String ?? "", credit: row["credit"] as? String ?? "")
    }

    func testNewNotesHaveNoMarkerAndOldMarkersStrip() throws {
        let f = try paprika()
        for row in try XCTUnwrap(f["strip"] as? [[String: Any]]) {
            XCTAssertEqual(RecipeFormat.stripMarker(row["body"] as? String ?? ""), row["stripped"] as? String)
        }
        for row in try XCTUnwrap(f["recipes"] as? [[String: Any]]) {
            XCTAssertFalse((row["markdown"] as? String ?? "").contains("paprika:"), row["case"] as? String ?? "")
        }
    }

    func testStoreMatchesTheWeb() throws {
        let store = try XCTUnwrap(paprika()["store"] as? [String: Any])
        let entries = try XCTUnwrap(store["entries"] as? [Any]).compactMap(entry)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(RecipeFormat.storeBody(entries), store["body"] as? String)
        XCTAssertEqual(RecipeFormat.storeBody(entries.reversed()), store["body"] as? String)
        XCTAssertEqual(RecipeFormat.readStore(store["body"] as? String ?? ""), entries)
        XCTAssertEqual(RecipeFormat.storeBody([]), store["empty"] as? String)
        XCTAssertEqual(RecipeFormat.readStore(store["empty"] as? String ?? ""), [])
        XCTAssertEqual(RecipeFormat.storeID(folder: "Recipes/Dinner"), RecipeFormat.storeID(folder: "Recipes"))
        XCTAssertNotEqual(RecipeFormat.storeID(folder: "Recipes"), RecipeFormat.storeID(folder: "Recipes 2"))
        XCTAssertTrue(RecipeFormat.isStore(path: "Recipes/_recipes.md", body: ""))
        XCTAssertTrue(RecipeFormat.isStore(path: "Recipes/other.md", body: store["body"] as? String ?? ""))
        XCTAssertFalse(RecipeFormat.isStore(path: "Recipes/Gumbo.md", body: "# Gumbo\n"))
    }

    func testMarkersMigrateIntoTheStore() throws {
        let f = try paprika()
        let migrate = try XCTUnwrap(f["migrate"] as? [String: Any])
        let before = try XCTUnwrap(migrate["entries"] as? [Any]).compactMap(entry)
        let (entries, changed) = RecipeFormat.migrate(try noteTexts(migrate["notes"]), entries: before)
        XCTAssertEqual(changed, try noteTexts(migrate["changed"]))
        let store = try XCTUnwrap(f["store"] as? [String: Any])
        XCTAssertEqual(RecipeFormat.storeBody(entries), store["body"] as? String)
        XCTAssertTrue(changed.allSatisfy { !$0.body.contains("paprika:") })
        let again = RecipeFormat.migrate(changed, entries: entries)
        XCTAssertEqual(again.entries, entries)
        XCTAssertEqual(again.changed, [])
    }

    func testReimportUpdatesOrSkipsInsteadOfDuplicating() throws {
        for row in try XCTUnwrap(paprika()["importActions"] as? [[String: Any]]) {
            let exists = row["exists"] as? Bool ?? false
            let action = RecipeFormat.importAction(entry(row["entry"]), hash: row["hash"] as? String ?? "", exists: { _ in exists })
            XCTAssertEqual(action.rawValue, row["action"] as? String, row["case"] as? String ?? "")
        }
    }

    func testPlaceholderLinesMatchTheWeb() throws {
        let p = try XCTUnwrap(paprika()["placeholder"] as? [String: Any])
        let found = try XCTUnwrap(photo(p["photo"]))
        XCTAssertEqual(RecipeFormat.placeholderLine(found), p["line"] as? String)
        for row in try XCTUnwrap(p["with"] as? [[String: Any]]) {
            XCTAssertEqual(RecipeFormat.withPlaceholder(row["body"] as? String ?? "", found), row["result"] as? String)
        }
        for row in try XCTUnwrap(p["without"] as? [[String: Any]]) {
            let body = row["body"] as? String ?? ""
            XCTAssertEqual(RecipeFormat.photoTarget(body), row["target"] as? String)
            XCTAssertEqual(RecipeFormat.withoutPlaceholder(body), row["result"] as? String)
        }
        for row in try XCTUnwrap(p["source"] as? [[String: Any]]) {
            XCTAssertEqual(RecipeFormat.sourceURL(in: row["body"] as? String ?? ""), row["url"] as? String)
        }
        let search = try XCTUnwrap(p["search"] as? [String: Any])
        let title = search["title"] as? String ?? ""
        XCTAssertEqual(RecipeFormat.openverseURL(title), search["openverse"] as? String)
        XCTAssertEqual(RecipeFormat.commonsURL(title), search["commons"] as? String)
        for skipped in try XCTUnwrap(search["skipped"] as? [String]) {
            XCTAssertEqual(RecipeFormat.searchTitle(skipped), "", skipped)
        }
        let openverse = try XCTUnwrap(p["openverse"] as? [String: Any])
        XCTAssertEqual(RecipeFormat.openversePhoto(openverse["response"]), photo(openverse["photo"]))
        XCTAssertNil(RecipeFormat.openversePhoto(openverse["empty"]))
        let commons = try XCTUnwrap(p["commons"] as? [String: Any])
        XCTAssertEqual(RecipeFormat.commonsPhoto(commons["response"]), photo(commons["photo"]))
        XCTAssertNil(RecipeFormat.commonsPhoto(commons["empty"]))
    }

    /// Fakes for the page, Openverse, and Commons that record which were asked, in order.
    private final class FakeSources {
        var asked: [String] = []
        var page: Result<RecipeFormat.PlaceholderPhoto?, Error> = .success(nil)
        var openverse: Result<Any, Error> = .success(["results": []])
        var commons: Result<Any, Error> = .success(["query": ["pages": []]])

        var sources: RecipeFormat.PlaceholderSources {
            RecipeFormat.PlaceholderSources(
                pagePhoto: { _ in self.asked.append("page"); return try self.page.get() },
                getJSON: { url in
                    if url.contains("openverse") { self.asked.append("openverse"); return try self.openverse.get() }
                    self.asked.append("commons"); return try self.commons.get()
                })
        }
    }

    private func lookup(_ fake: FakeSources, title: String = "Gumbo", source: String? = "https://example.com/gumbo") async -> RecipeFormat.PlaceholderResult {
        await RecipeFormat.findPlaceholder(RecipeFormat.placeholderLookups(title: title, source: source, sources: fake.sources))
    }

    func testPlaceholderFallbackOrder() async throws {
        let p = try XCTUnwrap(paprika()["placeholder"] as? [String: Any])
        let openverse = try XCTUnwrap(p["openverse"] as? [String: Any])
        let commons = try XCTUnwrap(p["commons"] as? [String: Any])
        let page = RecipeFormat.PlaceholderPhoto(url: "data:image/jpeg;base64,aGVsbG8=", credit: "From example.com")

        let fromPage = FakeSources()
        fromPage.page = .success(page)
        let first = await lookup(fromPage)
        XCTAssertEqual(first, .found(page))
        XCTAssertEqual(fromPage.asked, ["page"])

        let fromOpenverse = FakeSources()
        fromOpenverse.openverse = .success(openverse["response"] as Any)
        let second = await lookup(fromOpenverse)
        XCTAssertEqual(second, .found(try XCTUnwrap(photo(openverse["photo"]))))
        XCTAssertEqual(fromOpenverse.asked, ["page", "openverse"])

        let fromCommons = FakeSources()
        fromCommons.page = .failure(URLError(.timedOut))
        fromCommons.openverse = .failure(URLError(.badServerResponse))
        fromCommons.commons = .success(commons["response"] as Any)
        let third = await lookup(fromCommons)
        XCTAssertEqual(third, .found(try XCTUnwrap(photo(commons["photo"]))))
        XCTAssertEqual(fromCommons.asked, ["page", "openverse", "commons"])

        let nothing = FakeSources()
        let none = await lookup(nothing)
        XCTAssertEqual(none, .notFound)
        XCTAssertEqual(nothing.asked, ["page", "openverse", "commons"])

        let offline = FakeSources()
        offline.commons = .failure(URLError(.notConnectedToInternet))
        let failed = await lookup(offline)
        XCTAssertEqual(failed, .failed)

        let untitled = FakeSources()
        let skipped = await lookup(untitled, title: "New recipe", source: nil)
        XCTAssertEqual(skipped, .notFound)
        XCTAssertEqual(untitled.asked, [])
    }
}
