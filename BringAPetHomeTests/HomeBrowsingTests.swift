import UIKit
import XCTest
@testable import BringAPetHome

@MainActor
final class HomeBrowsingTests: XCTestCase {
    private let storyboard = UIStoryboard(name: "Main", bundle: nil)

    func testEditorRestoresSelectedOptions() throws {
        let editor = try XCTUnwrap(storyboard.instantiateViewController(
            withIdentifier: "HomeFilterViewController") as? HomeFilterViewController)
        editor.filter = Filter(kind: "貓", sex: "F", bodytype: "MEDIUM", areaPkid: 3)
        editor.loadViewIfNeeded()

        XCTAssertTrue(editor.catButton.isSelected)
        XCTAssertTrue(editor.girlButton.isSelected)
        XCTAssertTrue(editor.mediumButton.isSelected)
        XCTAssertFalse(editor.dogButton.isSelected)
        XCTAssertNotNil(editor.view.findButton(named: "新北市"))
    }

    func testHomeHasNamedFilterEntry() throws {
        let (home, _) = try makeHome()
        XCTAssertEqual(home.navigationItem.rightBarButtonItem?.title, "篩選")
    }

    func testAnimalWithMissingPhotoFieldIsStillDecodable() throws {
        let animal = try decodeAnimal(photo: nil)
        XCTAssertEqual(animal.animalId, 101)
        XCTAssertEqual(try decodeAnimal(photo: NSNull()).animalId, 101)
    }

    func testSuccessfulPageWithMissingPhotoStillShowsTheAnimal() async throws {
        let (home, loader) = try makeHome()
        await loader.finish(0, with: .success([try decodeAnimal(photo: nil)]))
        XCTAssertEqual(home.animalDatas.map(\.animalId), [101])
        XCTAssertEqual(home.collectionView.numberOfItems(inSection: 0), 1)
        XCTAssertNil(home.view.findButton(named: "調整篩選"))
    }

    func testAnimalWithMissingContactFieldsIsStillDecodable() throws {
        let animal = try decodeAnimal(photo: nil, missingContact: true)
        XCTAssertEqual(animal.animalId, 101)
    }

    func testAppliedFiltersSurviveEditingAndAllowIndividualRemoval() throws {
        let (home, loader) = try makeHome()
        let navigation = UINavigationController(rootViewController: home)
        let editor = try openEditor(from: home, in: navigation)
        editor.filter = Filter(kind: "貓", areaPkid: 2)
        editor.sendFilterButton(editor.filterButton)

        let cancelledEditor = try openEditor(from: home, in: navigation)
        XCTAssertTrue(cancelledEditor.catButton.isSelected)
        XCTAssertEqual(cancelledEditor.filter.areaPkid, 2)
        cancelledEditor.selectDog(cancelledEditor.dogButton as Any)
        navigation.popViewController(animated: false)
        XCTAssertEqual(loader.requests.last?.filter, Filter(kind: "貓", areaPkid: 2))

        let reopened = try openEditor(from: home, in: navigation)
        XCTAssertTrue(reopened.catButton.isSelected)
        reopened.selectSmall(reopened.smallButton as Any)
        reopened.sendFilterButton(reopened.filterButton)
        XCTAssertEqual(loader.requests.last?.filter, Filter(kind: "貓", bodytype: "SMALL", areaPkid: 2))
        let areaButton = try XCTUnwrap(home.view.findButton(named: "臺北市 ×"))
        areaButton.sendActions(for: .touchUpInside)
        XCTAssertEqual(loader.requests.last?.filter, Filter(kind: "貓", bodytype: "SMALL"))
        XCTAssertNil(home.view.findButton(named: "臺北市 ×"))
        XCTAssertNotNil(home.view.findButton(named: "貓 ×"))
        XCTAssertNotNil(home.view.findButton(named: "小型 ×"))
    }

    func testLatestFilterIgnoresOlderSuccessAndFailure() async throws {
        let (home, loader) = try makeHome()
        let editor = HomeFilterViewController()
        home.selectFilterViewController(editor, didSelect: Filter(kind: "狗"))
        home.selectFilterViewController(editor, didSelect: Filter(kind: "貓", bodytype: "SMALL"))
        guard loader.requests.count == 3 else {
            return XCTFail("首頁載入與兩次篩選應各自送出請求")
        }

        let photo = "https://example.com/animal.jpg"
        await loader.finish(2, with: .success([try decodeAnimal(photo: photo, id: 303)]))
        await loader.finish(1, with: .success([try decodeAnimal(photo: photo, id: 202)]))
        await loader.finish(0, with: .failure(URLError(.notConnectedToInternet)))
        XCTAssertEqual(home.animalDatas.map(\.animalId), [303])
        XCTAssertNil(home.view.findButton(named: "重試"))
    }

    func testClearAllOnlyChangesTheDraftUntilApplied() throws {
        let (home, loader) = try makeHome()
        let navigation = UINavigationController(rootViewController: home)
        home.selectFilterViewController(HomeFilterViewController(), didSelect: Filter(kind: "貓"))
        let editor = try openEditor(from: home, in: navigation)
        let clear = try XCTUnwrap(editor.navigationItem.rightBarButtonItem)
        XCTAssertEqual(clear.title, "清除全部")
        let action = try XCTUnwrap(clear.action)
        UIApplication.shared.sendAction(action, to: clear.target, from: clear, for: nil)
        XCTAssertEqual(editor.filter, Filter())
        XCTAssertFalse(editor.catButton.isSelected)
        XCTAssertEqual(loader.requests.last?.filter, Filter(kind: "貓"))
        XCTAssertTrue(navigation.topViewController === editor)
        editor.sendFilterButton(editor.filterButton)
        XCTAssertEqual(loader.requests.count, 3)
        XCTAssertNil(loader.requests.last?.filter)
        XCTAssertNil(home.view.findButton(named: "貓 ×"))
    }

    func testFirstLoadFailureCanRetryWithoutShowingFilteredEmptyState() async throws {
        let (home, loader) = try makeHome()
        await loader.finish(0, with: .failure(URLError(.notConnectedToInternet)))
        XCTAssertNil(home.view.findButton(named: "調整篩選"))
        XCTAssertTrue(home.view.containsLabel("暫時載不到收容所資料"))
        let retry = try XCTUnwrap(home.view.findButton(named: "重試"))
        retry.sendActions(for: .touchUpInside)
        XCTAssertEqual(loader.requests.last?.skip, 0)
        await loader.finish(1, with: .success([try decodeAnimal(photo: "")]))
        XCTAssertEqual(home.animalDatas.map(\.animalId), [101])
        XCTAssertNil(home.view.findButton(named: "重試"))
    }

    func testNextPageFailureRetriesFromTheSameOffsetAndKeepsTheList() async throws {
        let (home, loader) = try makeHome()
        let firstPage = try (1...20).map { try decodeAnimal(photo: "", id: $0) }
        await loader.finish(0, with: .success(firstPage))
        guard loader.requests.count == 2 else { return XCTFail("首批滿頁後應預抓下一頁") }
        XCTAssertEqual(loader.requests[1].skip, 20)

        await loader.finish(1, with: .failure(URLError(.timedOut)))
        XCTAssertEqual(home.animalDatas.map(\.animalId), firstPage.map(\.animalId))
        let retry = try XCTUnwrap(home.view.findButton(named: "重試"))
        retry.sendActions(for: .touchUpInside)
        XCTAssertEqual(loader.requests.last?.skip, 20)
        await loader.finish(2, with: .success([try decodeAnimal(photo: nil, id: 21)]))
        XCTAssertEqual(home.animalDatas.map(\.animalId), Array(1...21))
        XCTAssertNil(home.view.findButton(named: "重試"))
    }

    func testRefreshFailureKeepsAnimalsAndRetryCanShowTrueEmptyState() async throws {
        let (home, loader) = try makeHome()
        let navigation = UINavigationController(rootViewController: home)
        let editor = HomeFilterViewController()
        home.selectFilterViewController(editor, didSelect: Filter(kind: "貓"))
        guard loader.requests.count == 2 else { return XCTFail("篩選應立即開始查詢") }
        await loader.finish(1, with: .success([try decodeAnimal(photo: "  ")]))
        XCTAssertEqual(home.animalDatas.map(\.animalId), [101])
        XCTAssertNil(home.view.findButton(named: "調整篩選"))

        home.headerRefresh()
        XCTAssertEqual(loader.requests.count, 3)
        await loader.finish(2, with: .failure(URLError(.notConnectedToInternet)))
        XCTAssertEqual(home.animalDatas.map(\.animalId), [101])
        let retry = try XCTUnwrap(home.view.findButton(named: "重試"))
        retry.sendActions(for: .touchUpInside)
        guard loader.requests.count == 4 else { return XCTFail("重試應重新送出查詢") }
        XCTAssertEqual(loader.requests.last?.filter, Filter(kind: "貓"))
        await loader.finish(3, with: .success([]))
        XCTAssertTrue(home.animalDatas.isEmpty)
        XCTAssertTrue(home.view.containsLabel("沒有符合條件的動物"))
        let adjust = try XCTUnwrap(home.view.findButton(named: "調整篩選"))
        adjust.sendActions(for: .touchUpInside)
        let reopened = try XCTUnwrap(navigation.topViewController as? HomeFilterViewController)
        reopened.loadViewIfNeeded()
        XCTAssertTrue(reopened.catButton.isSelected)
    }

    private func makeHome() throws -> (HomeViewController, AnimalLoader) {
        let home = try XCTUnwrap(storyboard.instantiateViewController(
            withIdentifier: "HomeViewController") as? HomeViewController)
        let loader = AnimalLoader()
        home.loadAnimals = loader.load
        home.loadViewIfNeeded()
        return (home, loader)
    }

    private func openEditor(from home: HomeViewController,
                            in navigation: UINavigationController) throws -> HomeFilterViewController {
        let button = try XCTUnwrap(home.navigationItem.rightBarButtonItem)
        let action = try XCTUnwrap(button.action)
        UIApplication.shared.sendAction(action, to: button.target, from: button, for: nil)
        let editor = try XCTUnwrap(navigation.topViewController as? HomeFilterViewController)
        editor.loadViewIfNeeded()
        return editor
    }

    private func decodeAnimal(photo: Any?, id: Int = 101, missingContact: Bool = false) throws -> AnimalData {
        var fields: [String: Any] = [
            "animal_id": id, "animal_place": "", "animal_kind": "貓", "animal_area_pkid": 3,
            "animal_sex": "F", "animal_bodytype": "SMALL", "animal_colour": "", "animal_age": "",
            "animal_status": "OPEN", "animal_remark": "", "animal_opendate": "", "shelter_name": "",
            "shelter_address": "", "shelter_tel": "", "animal_Variety": "", "animal_sterilization": "",
            "animal_title": "", "cDate": "", "album_update": ""
        ]
        fields["album_file"] = photo
        if missingContact {
            fields["shelter_address"] = NSNull()
            fields.removeValue(forKey: "shelter_tel")
        }
        return try JSONDecoder().decode(AnimalData.self, from: JSONSerialization.data(withJSONObject: fields))
    }
}

@MainActor
private final class AnimalLoader {
    struct Request {
        let skip: Int
        let filter: Filter?
        let complete: (BringAPetHome.Result<[AnimalData]>) -> Void
    }

    private(set) var requests: [Request] = []

    func load(
        skip: Int, top: Int, filter: Filter?, completion: @escaping (BringAPetHome.Result<[AnimalData]>) -> Void
    ) {
        requests.append(Request(skip: skip, filter: filter, complete: completion))
    }

    func finish(_ index: Int, with result: BringAPetHome.Result<[AnimalData]>) async {
        guard requests.indices.contains(index) else { return XCTFail("缺少第 \(index + 1) 筆請求") }
        requests[index].complete(result)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}

private extension UIView {
    func containsLabel(_ text: String) -> Bool {
        guard !isHidden else { return false }
        return (self as? UILabel)?.text == text || subviews.contains { $0.containsLabel(text) }
    }

    func findButton(named title: String) -> UIButton? {
        guard !isHidden else { return nil }
        if let button = self as? UIButton,
           button.currentTitle == title || button.configuration?.title == title
            || button.accessibilityLabel == title {
            return button
        }
        return subviews.lazy.compactMap { $0.findButton(named: title) }.first
    }
}
