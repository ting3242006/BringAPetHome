import UIKit
import WebKit
import XCTest
@testable import BringAPetHome

@MainActor
final class ReleaseRegressionTests: XCTestCase {
    private let storyboard = UIStoryboard(name: "Main", bundle: nil)

    private func showEditor() throws -> (UIWindow, EditProfileViewController) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let editor = try XCTUnwrap(storyboard.instantiateViewController(
            withIdentifier: "EditProfileViewController") as? EditProfileViewController)
        window.rootViewController = UINavigationController(rootViewController: editor)
        window.isHidden = false
        window.layoutIfNeeded()
        CATransaction.flush()
        return (window, editor)
    }

    private let original: [String: Any] = [
        "id": "test", "name": "Tester", "blockedUser": ["a", "b"], "extra": ["preserve": true]
    ]

    func testOldOrUnknownLoginStopsBeforeDocumentAccess() async {
        for date in [nil, Date(timeIntervalSinceNow: -300), Date(timeIntervalSinceNow: 60)] {
            let result = await UserFirebaseManager().deleteAccount(lastSignInDate: date, deleteDocument: {
                XCTFail("必須先重新登入")
                return nil
            }, deleteUser: { XCTFail("不可刪除帳號") }, restoreDocument: { _ in XCTFail("不可寫入") })
            XCTAssertEqual(result, .requiresRecentLogin)
        }
    }

    func testDocumentFailureLeavesAccountIntact() async throws {
        for code in [URLError.notConnectedToInternet, .noPermissionsToReadFile] {
            let (window, editor) = try showEditor()
            defer { window.isHidden = true }
            let manager = UserFirebaseManager()
            manager.userData = UserModel(id: "test", name: "Tester", email: "", image: "", blockedUser: [])
            editor.performDeletion = {
                await manager.deleteAccount(lastSignInDate: Date(), deleteDocument: {
                    throw URLError(code)
                }, deleteUser: { XCTFail("不可刪除帳號") }, restoreDocument: { _ in XCTFail("不可覆寫文件") })
            }
            await editor.deleteAccount()
            let alert = try XCTUnwrap(editor.presentedViewController as? UIAlertController)
            XCTAssertEqual(alert.message, "請稍後再試。")
            XCTAssertTrue(editor.deleteAccountButton.isEnabled)
            XCTAssertEqual(manager.userData?.id, "test")
        }
    }

    func testMissingDocumentStillAllowsAccountDeletion() async {
        var deleted = false
        let result = await UserFirebaseManager().deleteAccount(lastSignInDate: Date(), deleteDocument: {
            nil
        }, deleteUser: { deleted = true }, restoreDocument: { _ in XCTFail("不可新增文件") })
        XCTAssertTrue(deleted)
        XCTAssertEqual(result, .deleted)
    }

    func testAuthFailureRestoresAllFieldsBeforeShowingAlert() async throws {
        for error in [NSError(domain: "FIRAuthErrorDomain", code: 17014), URLError(.timedOut) as NSError] {
            let (window, editor) = try showEditor()
            defer { window.isHidden = true }
            let manager = UserFirebaseManager()
            manager.userData = UserModel(id: "test", name: "Tester", email: "", image: "", blockedUser: [])
            var document: [String: Any]? = original
            editor.performDeletion = { [weak editor] in
                XCTAssertEqual(editor?.deleteAccountButton.isEnabled, false)
                return await manager.deleteAccount(lastSignInDate: Date(), deleteDocument: {
                    defer { document = nil }
                    return document
                }, deleteUser: {
                    XCTAssertNil(document)
                    throw error
                }, restoreDocument: { fields in
                    XCTAssertNil(editor?.presentedViewController)
                    document = fields
                })
            }
            await editor.deleteAccount()
            XCTAssertEqual(try XCTUnwrap(document) as NSDictionary, original as NSDictionary)
            XCTAssertEqual(manager.userData?.id, "test")
            XCTAssertTrue(editor.navigationController?.topViewController === editor)
            XCTAssertTrue(editor.deleteAccountButton.isEnabled)
            let alert = try XCTUnwrap(editor.presentedViewController as? UIAlertController)
            XCTAssertEqual(alert.title, "帳號刪除失敗")
            XCTAssertEqual(alert.message?.contains("先登出再登入"), error.code == 17014)
        }
    }

    func testMissingDocumentIsNotCreatedWhenAuthRejects() async {
        let result = await UserFirebaseManager().deleteAccount(lastSignInDate: Date(), deleteDocument: {
            nil
        }, deleteUser: { throw URLError(.timedOut) }, restoreDocument: { _ in XCTFail("不可新增文件") })
        XCTAssertEqual(result, .failed)
    }

    func testRestoreFailureDoesNotReportSuccess() async {
        let result = await UserFirebaseManager().deleteAccount(lastSignInDate: Date(), deleteDocument: {
            original
        }, deleteUser: { throw URLError(.timedOut) }, restoreDocument: { _ in throw URLError(.timedOut) })
        XCTAssertEqual(result, .restoreFailed)
    }

    func testSuccessfulDeletionClearsCacheAndRestoresStoryboardRoot() async throws {
        let (window, editor) = try showEditor()
        defer { window.isHidden = true }
        let manager = UserFirebaseManager()
        manager.userData = UserModel(id: "test", name: "Tester", email: "", image: "", blockedUser: [])
        var calls: [String] = []
        editor.performDeletion = { [weak window, original] in
            await manager.deleteAccount(lastSignInDate: Date(), deleteDocument: {
                calls.append("document")
                return original
            }, deleteUser: {
                XCTAssertTrue(window?.rootViewController is UINavigationController)
                calls.append("auth")
            }, restoreDocument: { _ in XCTFail("成功時不可寫回文件") })
        }
        await editor.deleteAccount()
        XCTAssertEqual(calls, ["document", "auth"])
        XCTAssertNil(manager.userData)
        XCTAssertTrue(window.rootViewController is MainTabBarController)
    }

    func testConfirmationRemindsUserToSignInAgain() throws {
        let (window, editor) = try showEditor()
        defer { window.isHidden = true }
        editor.deleteAccount(editor.deleteAccountButton as Any)
        let alert = try XCTUnwrap(editor.presentedViewController as? UIAlertController)
        XCTAssertEqual(alert.message, "確定要刪除嗎? 如要刪除，請先登出再登入一次")
    }

    func testPrivacyPageLoadsWebViewAndProvidesCloseAction() {
        let page = PrivacyPolicyViewController()
        page.loadViewIfNeeded()
        let browser = page.webView
        XCTAssertTrue(browser.superview === page.view)
        XCTAssertTrue(browser.navigationDelegate === page)
        XCTAssertTrue(browser.isLoading || browser.url != nil)
        XCTAssertNotNil(page.navigationItem.leftBarButtonItem?.action)
    }

    func testAreaNames() {
        XCTAssertEqual(ShelterManager.shared.areaName(pkid: 2), "臺北市")
        XCTAssertEqual(ShelterManager.shared.areaName(pkid: 6), "桃園市")
    }

    func testLastDetailRowShowsGregorianAttribution() throws {
        let detail = try XCTUnwrap(storyboard.instantiateViewController(
            withIdentifier: "HomeDetailViewController") as? HomeDetailViewController)
        detail.loadViewIfNeeded()
        let table = try XCTUnwrap(detail.tableView)
        let last = IndexPath(row: table.numberOfRows(inSection: 0) - 1, section: 0)
        let cell = detail.tableView(table, cellForRowAt: last)
        let content = try XCTUnwrap(cell.contentConfiguration as? UIListContentConfiguration)
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        XCTAssertEqual(content.text, """
        資料來源：農業部 \(year) 年 動物認領養
        此開放資料依政府資料開放授權條款 (Open Government Data License) 進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。
        政府資料開放授權條款：https://data.gov.tw/license
        """)
        XCTAssertEqual(content.textProperties.numberOfLines, 0)
        XCTAssertTrue(content.textProperties.adjustsFontForContentSizeCategory)
    }
}
