import Foundation
import Testing
@testable import ZmistCore

struct KeyCheckerTests {
    @Test func aRefusedKeyIsInvalid() async {
        let checker = ServiceKeyChecker(transport: FakeHTTPTransport([.body(status: 401, Data())]))
        #expect(await checker.checkKey("k", for: .claudeAPIKey) == .invalid)
    }

    @Test func aServerErrorIsNotAVerdictOnTheKey() async {
        let checker = ServiceKeyChecker(transport: FakeHTTPTransport([.body(status: 529, Data())]))
        #expect(await checker.checkKey("k", for: .claudeAPIKey) == .couldNotCheck("HTTP 529"))
    }

    @Test func noConnectionIsNotAVerdictOnTheKey() async {
        let checker = ServiceKeyChecker(transport: FakeHTTPTransport([.failure(HTTPTransportError.unreachable("offline"))]))
        let result = await checker.checkKey("k", for: .sonioxAPIKey)
        guard case .couldNotCheck = result else {
            Issue.record("expected couldNotCheck, got \(result)")
            return
        }
    }

    @Test func theKeyTravelsInAHeaderAndNeverInTheURL() throws {
        for kind in [SecretKind.claudeAPIKey, .sonioxAPIKey] {
            let request = try #require(ServiceKeyChecker.checkRequest(key: "sk-ant-SECRET", for: kind))
            #expect(request.url?.absoluteString.contains("SECRET") == false)
            let headers = request.allHTTPHeaderFields ?? [:]
            #expect(headers.values.contains { $0.contains("sk-ant-SECRET") })
        }
    }

    @Test func zmistNeverCallsAWorkToolServiceToCheckItsToken() {
        #expect(ServiceKeyChecker.checkRequest(key: "token", for: .atlassianToken) == nil)
        #expect(ServiceKeyChecker.checkRequest(key: "token", for: .figmaToken) == nil)
    }
}

@MainActor
struct KeyEntryModelTests {
    @Test func aKeyThatWorksIsSavedAndShownMasked() async throws {
        let vault = InMemoryKeyVault()
        let model = KeyEntryModel(kind: .claudeAPIKey, vault: vault, checker: ScriptedKeyChecker(["sk-ant-abcdefgh1234": .works]))
        model.draft = " sk-ant-abcdefgh1234\n"
        await model.checkDraft()
        #expect(try vault.readSecret(.claudeAPIKey) == "sk-ant-abcdefgh1234")
        #expect(model.savedKeyMask?.hasSuffix("1234") == true)
    }

    @Test func anInvalidKeyIsNotSaved() async throws {
        let vault = InMemoryKeyVault()
        let model = KeyEntryModel(kind: .claudeAPIKey, vault: vault, checker: ScriptedKeyChecker([:]))
        model.draft = "wrong"
        await model.checkDraft()
        #expect(model.checkState == .finished(.invalid))
        #expect(try vault.readSecret(.claudeAPIKey) == nil)
    }

    @Test func aKeyThatCouldNotBeCheckedIsNotSaved() async throws {
        let vault = InMemoryKeyVault()
        let model = KeyEntryModel(kind: .sonioxAPIKey, vault: vault, checker: ScriptedKeyChecker(["k": .couldNotCheck("offline")]))
        model.draft = "k"
        await model.checkDraft()
        #expect(try vault.readSecret(.sonioxAPIKey) == nil)
    }

    @Test func aResultForAnEditedDraftIsDropped() async throws {
        let vault = InMemoryKeyVault()
        let checker = ScriptedKeyChecker(["old-key-123456789": .works], holdsUntilReleased: true)
        let model = KeyEntryModel(kind: .claudeAPIKey, vault: vault, checker: checker)
        model.draft = "old-key-123456789"
        let check = Task { await model.checkDraft() }
        await waitUntil { checker.isHolding }
        model.draft = "new-key"
        checker.release()
        await check.value
        #expect(try vault.readSecret(.claudeAPIKey) == nil)
        #expect(model.checkState == .notChecked)
    }

    @Test func aSecondTapWhileCheckingSendsNoSecondRequest() async {
        let checker = ScriptedKeyChecker(["k": .works], holdsUntilReleased: true)
        let model = KeyEntryModel(kind: .claudeAPIKey, vault: InMemoryKeyVault(), checker: checker)
        model.draft = "k"
        let first = Task { await model.checkDraft() }
        await waitUntil { checker.isHolding }
        await model.checkDraft()
        checker.release()
        await first.value
        #expect(checker.callCount == 1)
    }
}
