//
//  UserFirebaseManager.swift
//  BringAPetHome
//
//  Created by Ting on 2022/6/28.
//

import Foundation
import FirebaseAuth
import FirebaseFirestore
import AuthenticationServices

enum AccountDeletionResult {
    case deleted
    case requiresRecentLogin
    case failed
    case restoreFailed
}

class UserFirebaseManager {
    
    static let shared = UserFirebaseManager()
    private let dataBase = Firestore.firestore()
    var userData: UserModel?
    var friendData: UserModel?
    public var isUserBlocked: Bool = false
    
    func addUser(name: String, uid: String, email: String, image: String, blockedUser: [String]) {
        let user = dataBase.collection("User")
        let document = user.document(uid)
        let timeInterval = Date()
        let data: [String: Any] = [
            "email": email,
            "id": uid,
            "name": name,
            "createdTime": timeInterval,
            "image": image,
            "blockedUser": blockedUser
        ]
        document.setData(data) { error in
            if let error = error {
                print("Error(error)")
            } else {
                print("Document update!")
            }
        }
    }
    
    func fetchUser(userId: String, completion: @escaping (Result<UserModel>) -> Void) {
        dataBase.collection("User").whereField("id", isEqualTo: userId).getDocuments { querySnapshot, _ in
            guard let querySnapshot = querySnapshot else {
                return
            }
            for data in querySnapshot.documents {
                let userData = data.data(with: ServerTimestampBehavior.none)
                let userName = userData["name"] as? String ?? ""
                let userEmail = userData["email"] as? String ?? ""
                let userId = userData["id"] as? String ?? ""
                let userImage = userData["image"] as? String ?? ""
                let blockedUser = userData["blockedUser"] as? [String] ?? [""]
                let user = UserModel(id: userId, name: userName, email: userEmail, image: userImage, blockedUser: blockedUser)
                self.userData = user
            }
            completion(.success(self.userData ?? UserModel(id: "", name: "", email: "", image: "", blockedUser: [""])))
        }
    }
    
    func updateUserInfo(id: String, image: String, name: String, completion: @escaping (Result<Void>) -> Void) {
        dataBase.collection("User").document(id).updateData([
            "name": name,
            "image": image
        ]) { error in
            if let error = error {
                completion(.failure(error))
            } else {
                self.userData?.name = name
                self.userData?.image = image
                completion(.success(()))
            }
        }
    }
    
    var currentUserId: String? {
        Auth.auth().currentUser?.uid
    }

    var isLoggedIn: Bool {
        Auth.auth().currentUser != nil
    }

    func signOut() throws {
        try Auth.auth().signOut()
    }

    struct DeletionRecovery {
        let reload: (@escaping (Error?) -> Void) -> Void
        let signOut: () throws -> Void
        let waitForPendingWrites: (@escaping @Sendable (Error?) -> Void) -> Void

        func confirmsMissingAccount(after error: NSError) async -> Bool {
            if error.domain == AuthErrors.domain {
                let code = AuthErrorCode(rawValue: error.code)
                if code == .userNotFound { return true }
                guard code == .networkError || code == .internalError || code == .keychainError else { return false }
            } else if error.domain != NSURLErrorDomain {
                return false
            }

            // reload 查詢伺服器。只有明確收到 userNotFound 才跳過還原。
            let responses = AsyncStream<Bool> { continuation in
                reload { error in
                    let response = error as NSError?
                    continuation.yield(response?.domain == AuthErrors.domain &&
                        response?.code == AuthErrorCode.userNotFound.rawValue)
                    continuation.finish()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { continuation.finish() }
            }
            return await responses.first(where: { _ in true }) == true
        }
    }

    @MainActor
    func deleteAccount() async -> AccountDeletionResult {
        guard let user = Auth.auth().currentUser else { return .failed }
        let document = dataBase.collection("User").document(user.uid)
        let recovery = DeletionRecovery(reload: { user.reload(completion: $0) }, signOut: {
            // reload 可能已登出，且不可登出另一個使用者。
            if self.currentUserId == user.uid { try self.signOut() }
        }, waitForPendingWrites: { completion in
            self.dataBase.waitForPendingWrites(completion: completion)
        })
        return await deleteAccount(lastSignInDate: user.metadata.lastSignInDate, recovery: recovery, deleteDocument: {
            try await self.removeUserDocument(document)
        }, deleteUser: {
            try await user.delete()
        }, restoreDocument: { fields in
            try await Self.waitForWrite { completion in
                document.setData(fields, completion: completion)
            }
        })
    }

    @MainActor
    func deleteAccount(
        lastSignInDate: Date?,
        recovery: DeletionRecovery,
        deleteDocument: () async throws -> [String: Any]?,
        deleteUser: () async throws -> Void,
        restoreDocument: ([String: Any]) async throws -> Void
    ) async -> AccountDeletionResult {
        // 五分鐘只用於本機預檢，最終仍由 Auth 判定是否須重新登入。
        guard let lastSignInDate, (0..<300).contains(Date().timeIntervalSince(lastSignInDate)) else {
            return .requiresRecentLogin
        }

        let backup: [String: Any]?
        do {
            try await Self.waitForWrite(recovery.waitForPendingWrites)
            backup = try await deleteDocument()
        } catch let failure as DocumentDeletionFailure {
            return await restoreAfterFailure(failure.backupToRestore, using: restoreDocument, result: .failed)
        } catch {
            return .failed
        }

        do {
            try await deleteUser()
            userData = nil
            return .deleted
        } catch let authError as NSError {
            if await recovery.confirmsMissingAccount(after: authError) {
                userData = nil
                do {
                    try recovery.signOut()
                    return .deleted
                } catch {
                    return .failed
                }
            }
            let needsLogin = authError.domain == AuthErrors.domain &&
                authError.code == AuthErrorCode.requiresRecentLogin.rawValue
            return await restoreAfterFailure(backup, using: restoreDocument,
                                             result: needsLogin ? .requiresRecentLogin : .failed)
        }
    }

    @MainActor
    private func restoreAfterFailure(
        _ fields: [String: Any]?,
        using restore: ([String: Any]) async throws -> Void,
        result: AccountDeletionResult
    ) async -> AccountDeletionResult {
        guard let fields else { return result }
        do {
            try await restore(fields)
            return result
        } catch {
            return .restoreFailed
        }
    }

    // 交易只讀伺服器版本，離線時不排入待寫佇列。保留 UserModel 以外的原始欄位。
    private func removeUserDocument(_ document: DocumentReference) async throws -> [String: Any]? {
        let options = TransactionOptions()
        options.maxAttempts = 1
        return try await withCheckedThrowingContinuation { continuation in
            // 提交失敗時 SDK 不會傳回交易結果，先在交易外保留同一次讀取的內容。
            var fields: [String: Any]?
            dataBase.runTransaction(with: options, block: { transaction, errorPointer in
                do {
                    let snapshot = try transaction.getDocument(document)
                    fields = snapshot.data()
                    if snapshot.exists { transaction.deleteDocument(document) }
                    return nil
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }, completion: { _, error in
                if let error {
                    continuation.resume(throwing: DocumentDeletionFailure(fields: fields, cause: error as NSError))
                } else {
                    continuation.resume(returning: fields)
                }
            })
        }
    }

    // 只限制等待同步與寫回的時間，不取消佇列內的寫入，也不替刪除交易設逾時。
    @MainActor
    static func waitForWrite(_ start: (@escaping @Sendable (Error?) -> Void) -> Void) async throws {
        let results = AsyncStream<Bool> { continuation in
            start { error in
                continuation.yield(error == nil)
                continuation.finish()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { continuation.finish() }
        }
        guard await results.first(where: { _ in true }) == true else { throw STHTTPClientError.unexpectedError }
    }

    func checkUserEmail(userId: String, completion: @escaping (Result<UserModel>) -> Void) {
        print("checkUserEmail")
        dataBase.collection("User").whereField("id", isEqualTo: userId).getDocuments { querySnapshot, _ in
            print(querySnapshot, querySnapshot?.documents.count)
            if let querySnapshot = querySnapshot {
                if let document = querySnapshot.documents.first {
                    
                    for data in querySnapshot.documents {
                        let userData = data.data(with: ServerTimestampBehavior.none)
                        let userName = userData["name"] as? String ?? ""
                        let userEmail = userData["email"] as? String ?? ""
                        let userId = userData["id"] as? String ?? ""
                        let userImage = userData["image"] as? String ?? ""
                        let blockList = userData["blockedUser"] as? [String] ?? [""]
                        
                        let user = UserModel(id: userId, name: userName, email: userEmail, image: userImage, blockedUser: blockList)
                        self.friendData = user
                        let blockUser = user.blockedUser
                        self.isUserBlocked = blockUser.contains { (blockId) -> Bool in
                            blockId == self.friendData?.id
                        }
                    }
                    let blockList = self.userData?.blockedUser ?? []
                    self.isUserBlocked = blockList.contains { (blockId) -> Bool in
                        blockId == self.friendData?.id
                    }
                    if self.isUserBlocked == true {
                        let alertController = UIAlertController(
                            title: "找不到此用戶", message: "已經封鎖此用戶", preferredStyle: .alert)
                        let cancelAction = UIAlertAction(title: "確認", style: .cancel, handler: nil)
                        alertController.addAction(cancelAction)
                        alertController.present(alertController, animated: true)
                        
                    } else if self.isUserBlocked == false {
                        
                    }
                }
                print("Account is exist")                
            } else {
                UserFirebaseManager.shared.addUser(name: "name",
                                                   uid: Auth.auth().currentUser?.uid ?? "",
                                                   email: Auth.auth().currentUser?.email ?? "",
                                                   image: "image", blockedUser: ["blockedUser"])
            }
        }
    }
}

extension UserFirebaseManager {
    struct DocumentDeletionFailure: Error {
        let fields: [String: Any]?
        let cause: NSError

        var backupToRestore: [String: Any]? {
            guard cause.domain == FirestoreErrorDomain,
                  let code = FirestoreErrorCode.Code(rawValue: cause.code) else { return fields }
            switch code {
            case .permissionDenied, .unauthenticated, .failedPrecondition, .aborted, .notFound:
                return nil
            default:
                return fields
            }
        }
    }
}
