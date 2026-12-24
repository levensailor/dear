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
}
