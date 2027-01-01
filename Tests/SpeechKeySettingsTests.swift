import Security
import LocalAuthentication
import XCTest

@testable import AIReader

@MainActor
final class SpeechKeySettingsTests: XCTestCase {
    private let store = KeychainStub()
    private let valid = FishAudioKeyInfo(keyType: "scoped", effectiveScopes: ["tts:write"])
    private lazy var settings = SpeechKeySettings(keychain: store.keychain) { [valid] key in
        XCTAssertEqual(key, "candidate")
        return valid
    }

    func testFirstSaveRequiresSuccessfulAddAndCanRetry() async {
        store.addStatus = errSecInteractionNotAllowed
        settings.apiKey = "  candidate\n"
        let first = settings.saveAndTest()
        XCTAssertEqual(settings.status, .testing)
        XCTAssertFalse(settings.canSave)
        XCTAssertNil(settings.saveAndTest())
        await first?.value
        XCTAssertEqual(store.calls, [.update, .add])
        XCTAssertNil(store.value)
        XCTAssertEqual(settings.apiKey, "  candidate\n")
        assertFailure(settings, contains: "未能保存")

        store.addStatus = errSecSuccess
        await settings.saveAndTest()?.value
        XCTAssertEqual(store.calls, [.update, .add, .update, .add])
        XCTAssertEqual(store.value, "candidate")
        guard case .saved = settings.status else { return XCTFail("新增成功后应显示已保存") }
        settings.apiKey = "edited"
        XCTAssertEqual(settings.status, .idle)
    }

    func testReplacementFailurePreservesOldValueAndRetriesUpdateOnly() async {
        store.value = "original"
        store.updateStatus = errSecAuthFailed
        settings.apiKey = "candidate"
        await settings.saveAndTest()?.value
        XCTAssertEqual(store.value, "original")
        XCTAssertEqual(store.calls, [.update])
        XCTAssertEqual(settings.apiKey, "candidate")
        assertFailure(settings, contains: "未能保存")

        store.updateStatus = errSecSuccess
        await settings.saveAndTest()?.value
        XCTAssertEqual(store.value, "candidate")
        XCTAssertEqual(store.calls, [.update, .update])
        guard case .saved = settings.status else { return XCTFail("替换成功后应显示已保存") }
    }

    func testDuplicateOnAddDoesNotOverwriteConcurrentValue() async {
        store.value = "other"
        store.updateStatus = errSecItemNotFound
        store.addStatus = errSecDuplicateItem
        settings.apiKey = "candidate"
        await settings.saveAndTest()?.value
        XCTAssertEqual(store.calls, [.update, .add])
        XCTAssertEqual(store.value, "other")
        assertFailure(settings, contains: "未能保存")
    }

    func testBlankSaveCannotClearExistingValue() {
        store.value = "original"
        settings.apiKey = " \n"
        XCTAssertFalse(settings.canSave)
        XCTAssertNil(settings.saveAndTest())
        XCTAssertFalse(store.keychain.save(" \n"))
        XCTAssertTrue(store.calls.isEmpty)
        XCTAssertEqual(store.value, "original")
    }

    func testMissingPermissionDoesNotReplaceWorkingKey() async {
        store.value = "original"
        let model = SpeechKeySettings(keychain: store.keychain) { _ in
            FishAudioKeyInfo(keyType: "scoped", effectiveScopes: [])
        }
        model.apiKey = "candidate"
        await model.saveAndTest()?.value
        XCTAssertTrue(store.calls.isEmpty)
        XCTAssertEqual(store.value, "original")
        assertFailure(model, contains: "tts:write")
    }

    func testValidationFailureDoesNotWriteOrEchoTransportDetails() async {
        store.value = "original"
        let model = SpeechKeySettings(keychain: store.keychain) { key in
            throw FishAudioError.transport("private detail: \(key)")
        }
        model.apiKey = "candidate"
        await model.saveAndTest()?.value
        XCTAssertTrue(store.calls.isEmpty)
        XCTAssertEqual(store.value, "original")
        assertFailure(model, contains: "验证失败")
    }

    func testClearFailureKeepsInputAndRetryClearsIt() {
        store.value = "original"
        store.removeStatus = errSecInteractionNotAllowed
        settings.apiKey = "candidate"
        settings.clear()
        XCTAssertEqual(settings.apiKey, "candidate")
        XCTAssertEqual(store.value, "original")
        assertFailure(settings, contains: "未能从本机钥匙串清除")

        store.removeStatus = errSecSuccess
        settings.clear()
        XCTAssertEqual(store.calls, [.remove, .remove])
        XCTAssertNil(store.value)
        XCTAssertTrue(settings.apiKey.isEmpty)
        XCTAssertEqual(settings.status, .cleared)
    }

    func testClearingAbsentKeyIsIdempotent() {
        store.removeStatus = errSecItemNotFound
        settings.apiKey = "candidate"
        settings.clear()
        XCTAssertTrue(settings.apiKey.isEmpty)
        XCTAssertEqual(settings.status, .cleared)
        XCTAssertEqual(store.calls, [.remove])
    }

    func testLateValidationCannotUndoClearOrMaskClearFailure() async throws {
        for result in [errSecSuccess, errSecInteractionNotAllowed] {
            let stub = KeychainStub()
            stub.value = "original"
            stub.removeStatus = result
            let started = XCTestExpectation(description: "验证中")
            var pending: CheckedContinuation<FishAudioKeyInfo, Never>?
            let model = SpeechKeySettings(keychain: stub.keychain) { _ in
                await withCheckedContinuation {
                    pending = $0
                    started.fulfill()
                }
            }
            model.apiKey = "candidate"
            let task = try XCTUnwrap(model.saveAndTest())
            await fulfillment(of: [started], timeout: 5)
            model.clear()
            let status = model.status
            pending?.resume(returning: valid)
            await task.value
            XCTAssertEqual(model.status, status)
            XCTAssertEqual(stub.calls, [.remove])
            XCTAssertEqual(stub.value, result == errSecSuccess ? nil : "original")
        }
    }

    func testLateFailureAfterEditCannotDisplaceNewSuccess() async throws {
        let started = XCTestExpectation(description: "旧请求等待返回")
        var pending: CheckedContinuation<Void, Never>?
        let model = SpeechKeySettings(keychain: store.keychain) { [valid] key in
            if key == "stale" {
                await withCheckedContinuation {
                    pending = $0
                    started.fulfill()
                }
                throw FishAudioError.invalidKey
            }
            return valid
        }
        model.apiKey = "stale"
        let task = try XCTUnwrap(model.saveAndTest())
        await fulfillment(of: [started], timeout: 5)
        model.apiKey = "candidate"
        await model.saveAndTest()?.value
        pending?.resume()
        await task.value
        XCTAssertEqual(store.calls, [.update, .add])
        XCTAssertEqual(store.value, "candidate")
        guard case .saved = model.status else { return XCTFail("过期失败覆盖了新状态") }
    }

    func testConfigurationIsUnknownUntilExplicitRefreshAndNeverFillsDraft() {
        store.value = "original"
        XCTAssertEqual(settings.configuration, .unavailable)
        XCTAssertTrue(settings.canClear)
        XCTAssertEqual(store.queries, 0)
        settings.refreshConfiguration()
        XCTAssertEqual(settings.configuration, .saved)
        XCTAssertTrue(settings.apiKey.isEmpty)
        settings.apiKey = "  replacement draft\n"
        settings.refreshConfiguration()
        XCTAssertEqual(settings.apiKey, "  replacement draft\n")
        XCTAssertEqual(settings.status, .idle)
        XCTAssertEqual(store.queries, 2)
        XCTAssertTrue(store.calls.isEmpty)
    }

    func testEmptyDraftAndReappearanceKeepSavedConfigurationAndClearEntry() {
        store.value = "original"
        settings.refreshConfiguration()
        settings.apiKey = "candidate"
        for blank in ["", " \n"] {
            settings.apiKey = blank
            settings.refreshConfiguration()
            XCTAssertEqual(settings.apiKey, blank)
            XCTAssertEqual(settings.configuration, .saved)
            XCTAssertTrue(settings.canClear)
            XCTAssertFalse(settings.canSave)
            XCTAssertNil(settings.saveAndTest())
        }
        XCTAssertEqual(store.value, "original")
        XCTAssertTrue(store.calls.isEmpty)
    }

    func testOnlyMissingStatusReportsNoConfigurationAndErrorsNeverUseDebugFallback() {
        store.environment = ["AIREADER_FISH_API_KEY": "local-test"]
        for result in [errSecInteractionNotAllowed, errSecAuthFailed, errSecNotAvailable, errSecDecode] {
            store.queryResult = result
            settings.refreshConfiguration()
            XCTAssertEqual(settings.configuration, .unavailable)
            XCTAssertTrue(settings.canClear)
        }
        XCTAssertEqual(store.environmentReads, 0)
        store.queryResult = errSecSuccess
        settings.refreshConfiguration()
        XCTAssertEqual(settings.configuration, .saved)
        XCTAssertEqual(store.environmentReads, 0)
        store.environment = [:]
        store.queryResult = errSecItemNotFound
        settings.refreshConfiguration()
        XCTAssertEqual(settings.configuration, .missing)
        XCTAssertFalse(settings.canClear)
        XCTAssertTrue(settings.apiKey.isEmpty)
    }

    func testSavingAndClearingChangeConfigurationOnlyAfterSuccessfulStoreOperation() async {
        store.value = "original"
        settings.refreshConfiguration()
        store.updateStatus = errSecAuthFailed
        settings.apiKey = "candidate"
        await settings.saveAndTest()?.value
        XCTAssertEqual(settings.configuration, .saved)
        XCTAssertEqual(settings.apiKey, "candidate")
        store.updateStatus = errSecSuccess
        await settings.saveAndTest()?.value
        XCTAssertEqual(settings.configuration, .saved)
        settings.apiKey = ""
        store.removeStatus = errSecInteractionNotAllowed
        settings.clear()
        XCTAssertEqual(settings.configuration, .saved)
        XCTAssertTrue(settings.canClear)
        XCTAssertEqual(store.value, "candidate")
        store.removeStatus = errSecSuccess
        settings.clear()
        XCTAssertEqual(settings.configuration, .missing)
        XCTAssertFalse(settings.canClear)
        settings.refreshConfiguration()
        XCTAssertEqual(settings.configuration, .missing)
        XCTAssertTrue(settings.apiKey.isEmpty)
    }

    func testFirstSaveFailureAndSuccessDoNotDependOnDraftAsConfiguration() async {
        settings.refreshConfiguration()
        XCTAssertEqual(settings.configuration, .missing)
        store.addStatus = errSecInteractionNotAllowed
        settings.apiKey = "candidate"
        await settings.saveAndTest()?.value
        XCTAssertEqual(settings.configuration, .missing)
        XCTAssertEqual(settings.apiKey, "candidate")
        store.addStatus = errSecSuccess
        await settings.saveAndTest()?.value
        XCTAssertEqual(settings.configuration, .saved)
        settings.apiKey = ""
        XCTAssertEqual(settings.configuration, .saved)
        XCTAssertTrue(settings.canClear)
    }

    func testValidationFailuresLeaveExistingConfigurationAndDraftIntact() async {
        store.value = "original"
        for failsPermission in [true, false] {
            let model = SpeechKeySettings(keychain: store.keychain) { _ in
                if !failsPermission { throw FishAudioError.invalidKey }
                return FishAudioKeyInfo(keyType: "scoped", effectiveScopes: [])
            }
            model.refreshConfiguration()
            model.apiKey = "candidate"
            await model.saveAndTest()?.value
            XCTAssertEqual(model.configuration, .saved)
            XCTAssertTrue(model.canClear)
            XCTAssertEqual(model.apiKey, "candidate")
            XCTAssertEqual(store.value, "original")
        }
        XCTAssertTrue(store.calls.isEmpty)
    }

    func testEditedCancelledValidationCannotWriteOrDisplaceRefreshedConfiguration() async throws {
        store.value = "original"
        let started = XCTestExpectation(description: "等待旧验证")
        var pending: CheckedContinuation<FishAudioKeyInfo, Never>?
        let model = SpeechKeySettings(keychain: store.keychain) { _ in
            await withCheckedContinuation { pending = $0; started.fulfill() }
        }
        model.refreshConfiguration()
        model.apiKey = "candidate"
        let task = try XCTUnwrap(model.saveAndTest())
        await fulfillment(of: [started], timeout: 5)
        model.apiKey = ""
        store.queryResult = errSecInteractionNotAllowed
        model.refreshConfiguration()
        pending?.resume(returning: valid)
        await task.value
        XCTAssertEqual(model.configuration, .unavailable)
        XCTAssertEqual(model.status, .idle)
        XCTAssertTrue(model.apiKey.isEmpty)
        XCTAssertTrue(model.canClear)
        XCTAssertEqual(store.value, "original")
        XCTAssertTrue(store.calls.isEmpty)
    }

    func testLateValidationFailureAfterClearCannotRestoreConfiguration() async throws {
        store.value = "original"
        let started = XCTestExpectation(description: "等待失败返回")
        var pending: CheckedContinuation<Void, Never>?
        let model = SpeechKeySettings(keychain: store.keychain) { _ in
            await withCheckedContinuation { pending = $0; started.fulfill() }
            throw FishAudioError.invalidKey
        }
        model.refreshConfiguration()
        model.apiKey = "candidate"
        let task = try XCTUnwrap(model.saveAndTest())
        await fulfillment(of: [started], timeout: 5)
        model.clear()
        pending?.resume()
        await task.value
        XCTAssertEqual(model.configuration, .missing)
        XCTAssertEqual(model.status, .cleared)
        XCTAssertTrue(model.apiKey.isEmpty)
        XCTAssertEqual(store.calls, [.remove])
    }

    func testRefreshDuringValidationKeepsDraftAndAllowsSuccessfulSaveToSetConfiguration() async throws {
        let started = XCTestExpectation(description: "刷新时仍在验证")
        var pending: CheckedContinuation<FishAudioKeyInfo, Never>?
        let model = SpeechKeySettings(keychain: store.keychain) { _ in
            await withCheckedContinuation { pending = $0; started.fulfill() }
        }
        model.apiKey = "  candidate\n"
        let task = try XCTUnwrap(model.saveAndTest())
        await fulfillment(of: [started], timeout: 5)
        model.refreshConfiguration()
        XCTAssertEqual(model.status, .testing)
        XCTAssertEqual(model.configuration, .missing)
        XCTAssertEqual(model.apiKey, "  candidate\n")
        pending?.resume(returning: valid)
        await task.value
        XCTAssertEqual(model.configuration, .saved)
        XCTAssertEqual(model.apiKey, "  candidate\n")
        XCTAssertEqual(store.value, "candidate")
    }

    #if DEBUG
    func testConfigurationDebugSourceRequiresMissingItemAndHonorsSuccessfulClear() {
        store.environment = ["AIREADER_FISH_API_KEY": "  local-test\n"]
        settings.refreshConfiguration()
        XCTAssertEqual(settings.configuration, .debugDefault)
        XCTAssertTrue(settings.apiKey.isEmpty)
        XCTAssertTrue(settings.canClear)
        store.removeStatus = errSecAuthFailed
        settings.clear()
        settings.refreshConfiguration()
        XCTAssertEqual(settings.configuration, .debugDefault)
        store.removeStatus = errSecItemNotFound
        settings.clear()
        settings.refreshConfiguration()
        XCTAssertEqual(settings.configuration, .missing)
        XCTAssertFalse(settings.canClear)
        XCTAssertEqual(store.environmentReads, 2)
    }

    func testDebugDefaultOnlyFillsMissingKey() {
        let environment = ["AIREADER_FISH_API_KEY": "  local-test\n"]
        func load(_ status: OSStatus, _ value: String? = nil) -> String? {
            SpeechKeychain.resolve(status: status, data: value.map { Data($0.utf8) },
                                   environment: environment, defaults: store.defaults)
        }
        XCTAssertEqual(load(errSecItemNotFound), "local-test")
        XCTAssertEqual(load(errSecSuccess, "saved"), "saved")
        XCTAssertNil(load(errSecInteractionNotAllowed))
        XCTAssertNil(load(errSecSuccess, ""))
        XCTAssertNil(SpeechKeychain.resolve(status: errSecItemNotFound, data: nil, environment: [:],
                                           defaults: store.defaults))
        XCTAssertNil(SpeechKeychain.resolve(status: errSecItemNotFound, data: nil,
                                           environment: ["AIREADER_FISH_API_KEY": " \n"], defaults: store.defaults))
    }

    func testClearDisablesDebugDefaultOnlyOnSuccess() {
        for status in [errSecSuccess, errSecItemNotFound] {
            let stub = KeychainStub()
            func load() -> String? {
                SpeechKeychain.resolve(status: errSecItemNotFound, data: nil,
                                       environment: ["AIREADER_FISH_API_KEY": "local-test"], defaults: stub.defaults)
            }
            stub.removeStatus = errSecAuthFailed
            XCTAssertFalse(stub.keychain.delete())
            XCTAssertEqual(load(), "local-test")
            stub.removeStatus = status
            XCTAssertTrue(stub.keychain.delete())
            XCTAssertNil(load())
        }
    }
    #endif

    private func assertFailure(_ model: SpeechKeySettings, contains hint: String) {
        guard case .failed(let message) = model.status else { return XCTFail("应提示失败") }
        XCTAssertTrue(message.contains(hint))
        XCTAssertFalse(message.contains("candidate"))
        XCTAssertTrue(model.canSave)
    }
}

@MainActor
private final class KeychainStub {
    enum Call { case update, add, remove }
    let defaults = UserDefaults(suiteName: "SpeechKeySettingsTests.\(UUID())")!
    var calls: [Call] = []
    var value: String?
    var updateStatus: OSStatus = errSecSuccess
    var addStatus: OSStatus = errSecSuccess
    var removeStatus: OSStatus = errSecSuccess
    var queryResult: OSStatus?
    var queries = 0
    var environment: [String: String] = [:]
    var environmentReads = 0

    var keychain: SpeechKeychain {
        SpeechKeychain(defaults: defaults, update: { [self] _, attributes in
            calls.append(.update)
            guard value != nil else { return errSecItemNotFound }
            if updateStatus == errSecSuccess { value = decode(attributes) }
            return updateStatus
        }, add: { [self] attributes in
            calls.append(.add)
            let accessibility = (attributes as NSDictionary)[kSecAttrAccessible] as? String
            XCTAssertEqual(accessibility, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
            if addStatus == errSecSuccess { value = decode(attributes) }
            return addStatus
        }, remove: { [self] _ in
            calls.append(.remove)
            if removeStatus == errSecSuccess { value = nil }
            return removeStatus
        }, queryStatus: { [self] query in
            queries += 1
            let attributes = query as NSDictionary
            XCTAssertNil(attributes[kSecReturnData])
            XCTAssertNil(attributes[kSecReturnAttributes])
            XCTAssertNil(attributes[kSecReturnRef])
            XCTAssertNil(attributes[kSecReturnPersistentRef])
            XCTAssertNil(attributes[kSecValueData])
            XCTAssertEqual(attributes[kSecMatchLimit] as? String, kSecMatchLimitOne as String)
            XCTAssertEqual((attributes[kSecUseAuthenticationContext] as? LAContext)?.interactionNotAllowed, true)
            return queryResult ?? (value == nil ? errSecItemNotFound : errSecSuccess)
        }, configurationEnvironment: { [self] in
            environmentReads += 1
            return environment
        })
    }

    private func decode(_ attributes: CFDictionary) -> String? {
        guard let data = (attributes as NSDictionary)[kSecValueData] as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
