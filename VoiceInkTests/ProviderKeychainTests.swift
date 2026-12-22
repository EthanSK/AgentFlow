import Foundation
import Testing
@testable import VoiceInkPlusPlus

/// All secrets, failures and legacy values are fixtures. Tests never inspect
/// the developer's credentials or call a provider.
struct ProviderKeychainTests {
    private final class Fixture {
        let name = "ProviderKeychainTests." + UUID().uuidString
        lazy var preferences = UserDefaults(suiteName: name)!
        var values = [String: Data]()
        var blocked = false
        var refuseAdd = false
        var refuseUpdate = false
        var beforeReadback: (() -> Void)?
        var addCount = 0
        var store: KeychainService {
            KeychainService(store: ProviderKeychain(read: { account in
                if self.blocked { return .unavailable }
                return self.values[account].map(ProviderKeychain.Read.found) ?? .absent
            }, add: { account, data in
                guard !self.refuseAdd && self.values[account] == nil else { return false }
                self.values[account] = data
                self.addCount += 1
                self.beforeReadback?()
                return true
            }, update: { account, data in
                guard !self.refuseUpdate && self.values[account] != nil else { return false }
                self.values[account] = data
                return true
            }, remove: { account in
                guard !self.blocked else { return false }
                self.values[account] = nil
                return true
            }), defaults: preferences)
        }
        deinit { preferences.removePersistentDomain(forName: name) }
    }

    private let key = "openAIAPIKey"
    private let pref = "LocalKeychain_openAIAPIKey"
    private let old = Data("earlier".utf8)

    @Test func keychainMigratesInactiveProvidersAndCustomIDsOnce() {
        let f = Fixture()
        let accounts = [key, "geminiAPIKey", "customModel_\(UUID().uuidString)_APIKey",
                        "customAIProvider_\(UUID().uuidString)_APIKey"]
        for account in accounts { f.preferences.set(old, forKey: "LocalKeychain_" + account) }
        f.preferences.set("keep", forKey: "CurrentTranscriptionModel")
        let migration = f.store.migrate(domain: f.name)
        #expect(migration.checked == 4 && migration.verified == 4 && migration.reopened == 4)
        let reopened = f.store
        #expect(reopened.migrate().checked == 0 && f.addCount == 4)
        for account in accounts {
            #expect(f.preferences.object(forKey: "LocalKeychain_" + account) == nil)
            #expect(reopened.getString(forKey: account) == "earlier")
        }
        #expect(f.preferences.string(forKey: "CurrentTranscriptionModel") == "keep")
    }

    @Test func keychainKeepsTheWorkingValueWhenDeniedOrConflicting() {
        let f = Fixture()
        f.preferences.set(old, forKey: pref)
        f.blocked = true
        #expect(f.store.migrate().verified == 0)
        #expect(f.store.getString(forKey: key) == "earlier")
        #expect(!f.store.save("new", forKey: key))
        f.blocked = false
        f.refuseAdd = true
        #expect(f.store.migrate().verified == 0)
        f.values[key] = Data("different".utf8)
        #expect(f.store.migrate().verified == 0)
        #expect(!f.store.delete(forKey: key))
        #expect(!f.store.save("third", forKey: key))
        #expect(f.values[key] == Data("different".utf8))
        #expect(f.preferences.data(forKey: pref) == old)
    }

    @Test func keychainRetriesInterruptedReadbackWithoutDuplicatingTheItem() {
        let f = Fixture()
        f.preferences.set("earlier", forKey: pref)
        f.beforeReadback = { [weak f] in f?.blocked = true }
        #expect(f.store.migrate().verified == 0)
        #expect(f.preferences.string(forKey: pref) == "earlier")
        f.blocked = false
        #expect(f.store.migrate().verified == 1)
        #expect(f.addCount == 1 && f.preferences.object(forKey: pref) == nil)
        #expect(f.store.getString(forKey: key) == "earlier")
    }

    @Test func keychainNeverClearsAChangedPreferenceOrMismatchedReadback() {
        let f = Fixture()
        f.preferences.set(old, forKey: pref)
        let id = key
        f.beforeReadback = { [weak f] in f?.values[id] = Data("different".utf8) }
        #expect(f.store.migrate().verified == 0)
        #expect(f.preferences.data(forKey: pref) == old)
        f.values.removeAll()
        let name = pref
        f.beforeReadback = { [weak f] in f?.preferences.set("changed", forKey: name) }
        #expect(f.store.migrate().verified == 0)
        #expect(f.preferences.string(forKey: pref) == "changed")
    }

    @Test func keychainUpdatesInPlaceAndNeverWritesANewPreference() {
        let f = Fixture()
        #expect(f.store.save("first", forKey: key))
        f.refuseUpdate = true
        #expect(!f.store.save("second", forKey: key))
        #expect(f.store.getString(forKey: key) == "first")
        #expect(!f.store.importIfAbsent("third", forKey: key))
        f.refuseUpdate = false
        #expect(f.store.save("next", forKey: key))
        #expect(f.store.getString(forKey: key) == "next")
        #expect(f.preferences.object(forKey: pref) == nil)
        #expect(f.store.delete(forKey: key))
        #expect(!f.store.exists(forKey: key))
    }
}
