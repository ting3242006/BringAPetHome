import UIKit
import XCTest
@testable import BringAPetHome

@MainActor
final class AccountDeletionTests: XCTestCase {
    private let fields: [String: Any] = [
        "id": "test", "name": "Tester", "blockedUser": ["a", "b"], "extra": ["nested": true],
        "createdTime": Date(timeIntervalSince1970: 1_700_000_000)
    ]
    private let firestore = "FIRFirestoreErrorDomain"
    private var calls: [String] = []

    private func recovery(
        wait: @escaping (@escaping @Sendable (Error?) -> Void) -> Void = { $0(nil) }
    ) -> UserFirebaseManager.DeletionRecovery {
        UserFirebaseManager.DeletionRecovery(
            reload: { _ in XCTFail("不可查詢 Auth") }, signOut: { XCTFail("不可登出") },
            waitForPendingWrites: wait
        )
    }

    private func failedTransaction(
        fields: [String: Any]?, error: NSError, respond: Bool = true
    ) async -> AccountDeletionResult {
        await UserFirebaseManager().deleteAccount(
            lastSignInDate: Date(), recovery: recovery(), deleteDocument: {
                self.calls.append("transaction")
                throw UserFirebaseManager.DocumentDeletionFailure(fields: fields, cause: error)
            }, deleteUser: { XCTFail("不可刪除帳號") }, restoreDocument: { data in
                self.calls.append("restore")
                XCTAssertEqual(data as NSDictionary, fields as NSDictionary?)
                try await UserFirebaseManager.waitForWrite { completion in
                    if respond { completion(nil) }
                }
            }
        )
    }

    func testUnknownCommitRestoresOriginalExactlyOnce() async {
        let result = await failedTransaction(fields: fields, error: NSError(domain: firestore, code: 14))
        XCTAssertEqual(result, .failed)
        XCTAssertEqual(calls, ["transaction", "restore"])
    }

    func testUnknownCommitRestoreTimeout() async {
        let start = ContinuousClock.now
        let result = await failedTransaction(fields: fields, error: NSError(domain: firestore, code: 4), respond: false)
        XCTAssertEqual(result, .restoreFailed)
        XCTAssertEqual(calls, ["transaction", "restore"])
        XCTAssertLessThan(start.duration(to: .now), .seconds(8))
    }

    func testExplicitRejectionsDoNotRestore() async {
        for code in [7, 16, 9, 10, 5] {
            calls.removeAll()
            let result = await failedTransaction(fields: fields, error: NSError(domain: firestore, code: code))
            XCTAssertEqual(result, .failed)
            XCTAssertEqual(calls, ["transaction"], "Firestore code \(code)")
        }
    }

    func testOtherDomainWithSameCodeRestores() async {
        let result = await failedTransaction(fields: fields, error: NSError(domain: "Other", code: 7))
        XCTAssertEqual(result, .failed)
        XCTAssertEqual(calls, ["transaction", "restore"])
    }

    func testMissingDocumentAndUnknownCommitNeverCreatesEmptyDocument() async {
        let result = await failedTransaction(fields: nil, error: NSError(domain: firestore, code: 14))
        XCTAssertEqual(result, .failed)
        XCTAssertEqual(calls, ["transaction"])
    }

    func testReadFailureSkipsBothWrites() async {
        let result = await UserFirebaseManager().deleteAccount(
            lastSignInDate: Date(), recovery: recovery(), deleteDocument: { throw URLError(.notConnectedToInternet) },
            deleteUser: { XCTFail("不可刪除帳號") }, restoreDocument: { _ in XCTFail("不可寫回文件") }
        )
        XCTAssertEqual(result, .failed)
    }

    private func deleteAfterWaiting(
        login: Date = Date(), wait: @escaping (@escaping @Sendable (Error?) -> Void) -> Void
    ) async -> AccountDeletionResult {
        await UserFirebaseManager().deleteAccount(
            lastSignInDate: login, recovery: recovery(wait: wait),
            deleteDocument: { self.calls.append("document"); return self.fields },
            deleteUser: { self.calls.append("auth") }, restoreDocument: { _ in XCTFail("不可寫回") }
        )
    }

    func testStaleLoginStopsBeforeWaiting() async {
        let result = await deleteAfterWaiting(login: Date(timeIntervalSinceNow: -600)) { _ in
            XCTFail("不應等待")
        }
        XCTAssertEqual(result, .requiresRecentLogin)
        XCTAssertTrue(calls.isEmpty)
    }

    func testWaitErrorStopsDeletion() async {
        let result = await deleteAfterWaiting { $0(URLError(.cancelled)) }
        XCTAssertEqual(result, .failed)
        XCTAssertTrue(calls.isEmpty)
    }

    func testWaitTimeoutStopsDeletion() async {
        let start = ContinuousClock.now
        let result = await deleteAfterWaiting { _ in self.calls.append("wait") }
        XCTAssertEqual(result, .failed)
        XCTAssertEqual(calls, ["wait"])
        XCTAssertLessThan(start.duration(to: .now), .seconds(8))
    }

    func testWaitFinishesBeforeDeletion() async {
        let result = await deleteAfterWaiting { completion in
            self.calls.append("wait")
            DispatchQueue.main.async {
                self.calls.append("done")
                completion(nil)
            }
        }
        XCTAssertEqual(result, .deleted)
        XCTAssertEqual(calls, ["wait", "done", "document", "auth"])
    }

    func testKeychainMissingAccount() async {
        await checkKeychain(reloadError: NSError(domain: "FIRAuthErrorDomain", code: 17011), missing: true)
    }

    func testKeychainExistingAccount() async {
        await checkKeychain(reloadError: nil, missing: false)
    }

    func testKeychainUnknownAccount() async {
        await checkKeychain(reloadError: URLError(.timedOut), missing: false)
    }

    private func checkKeychain(reloadError: Error?, missing: Bool) async {
        let recovery = UserFirebaseManager.DeletionRecovery(reload: { completion in
            self.calls.append("reload")
            completion(reloadError)
        }, signOut: { self.calls.append("signOut") }, waitForPendingWrites: { $0(nil) })
        let result = await UserFirebaseManager().deleteAccount(
            lastSignInDate: Date(), recovery: recovery, deleteDocument: { self.fields },
            deleteUser: { throw NSError(domain: "FIRAuthErrorDomain", code: 17995) },
            restoreDocument: { data in
                XCTAssertEqual(data as NSDictionary, self.fields as NSDictionary)
                self.calls.append("restore")
            }
        )
        XCTAssertEqual(calls, ["reload", missing ? "signOut" : "restore"])
        XCTAssertEqual(result, missing ? .deleted : .failed)
    }

    func testFailureAfterEditorPopped() async throws {
        try await checkNavigation(result: .failed)
    }

    func testSuccessAfterEditorPopped() async throws {
        try await checkNavigation(result: .deleted)
    }

    func testFailureAfterTabChanged() async throws {
        try await checkNavigation(result: .requiresRecentLogin, changeTab: true)
    }

    private func checkNavigation(result: AccountDeletionResult, changeTab: Bool = false) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        let storyboard = UIStoryboard(name: "Main", bundle: nil)
        let editor = try XCTUnwrap(storyboard.instantiateViewController(
            withIdentifier: "EditProfileViewController") as? EditProfileViewController)
        let profile = UIViewController()
        let home = UIViewController()
        let navigation = UINavigationController(rootViewController: profile)
        navigation.pushViewController(editor, animated: false)
        let tabs = UITabBarController()
        tabs.viewControllers = [navigation, UINavigationController(rootViewController: home)]
        window.rootViewController = tabs
        window.isHidden = false
        window.layoutIfNeeded()
        CATransaction.flush()
        editor.performDeletion = { [weak navigation, weak tabs] in
            if changeTab {
                tabs?.selectedIndex = 1
            } else {
                navigation?.popViewController(animated: false)
            }
            await Task.yield()
            return result
        }
        await editor.deleteAccount()
        XCTAssertFalse(window.subviews.contains { $0 is UIActivityIndicatorView })
        XCTAssertTrue(tabs.view.isUserInteractionEnabled)
        if result == .deleted {
            XCTAssertTrue(window.rootViewController is MainTabBarController)
        } else {
            let visible = changeTab ? home : profile
            let alert = try XCTUnwrap(visible.presentedViewController as? UIAlertController)
            XCTAssertEqual(alert.title, "帳號刪除失敗")
            XCTAssertEqual(alert.message, changeTab ? "請先登出再登入，然後重新刪除帳號。" : "請稍後再試。")
        }
    }
}
