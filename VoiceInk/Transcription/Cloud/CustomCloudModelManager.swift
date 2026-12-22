import Foundation
import os

class CustomCloudModelManager: ObservableObject {
    static let shared = CustomCloudModelManager()
    
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "CustomCloudModelManager")
    private let userDefaults = UserDefaults.standard
    private var preservedUnreadableModels = false
    private let customModelsKey = "customCloudModels"
    
    @Published var customModels: [CustomCloudModel] = []
    
    private init() {
        loadCustomModels()
    }
    
    // MARK: - CRUD Operations
    
    private func addCustomModel(_ model: CustomCloudModel) {
        customModels.append(model)
        saveCustomModels()
    }

    @discardableResult
    func addCustomModel(_ model: CustomCloudModel, apiKey: String) -> Bool {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !preservedUnreadableModels, !trimmedKey.isEmpty,
              APIKeyManager.shared.saveCustomModelAPIKey(trimmedKey, forModelId: model.id) else {
            return false
        }

        addCustomModel(model)
        return true
    }

    func removeCustomModel(withId id: UUID) {
        guard APIKeyManager.shared.deleteCustomModelAPIKey(forModelId: id) else { return }
        customModels.removeAll { $0.id == id }
        saveCustomModels()
    }

    func updateCustomModel(_ updatedModel: CustomCloudModel) {
        if let index = customModels.firstIndex(where: { $0.id == updatedModel.id }) {
            customModels[index] = updatedModel
            saveCustomModels()
        }
    }
    
    // MARK: - Persistence
    
    private func loadCustomModels() {
        guard let data = userDefaults.data(forKey: customModelsKey) else {
            return
        }
        
        do {
            customModels = try JSONDecoder().decode([CustomCloudModel].self, from: data)
            // Only strip a legacy secret after all credentials were verified. Preserve
            // unknown fields rather than re-encoding the whole saved model schema.
            if var saved = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
               saved.contains(where: { $0["apiKey"] != nil }) {
                for i in saved.indices { saved[i].removeValue(forKey: "apiKey") }
                let cleaned = try JSONSerialization.data(withJSONObject: saved)
                if userDefaults.data(forKey: customModelsKey) == data {
                    userDefaults.set(cleaned, forKey: customModelsKey)
                }
            }
        } catch {
            // Keep the original bytes when a legacy credential cannot be migrated.
            preservedUnreadableModels = true
            logger.error("Could not load saved custom models. The original records were preserved.")
            customModels = []
        }
    }
    
    func saveCustomModels() {
        guard !preservedUnreadableModels else { return }
        do {
            let data = try JSONEncoder().encode(customModels)
            userDefaults.set(data, forKey: customModelsKey)
        } catch {
            logger.error("Failed to encode custom models: \(error, privacy: .public)")
        }
    }
    
    // MARK: - Validation

    func validateModelDetails(name: String, displayName: String, apiEndpoint: String, modelName: String, excludingId: UUID? = nil) -> [String] {
        var errors: [String] = []

        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append(String(localized: "Name cannot be empty"))
        }

        if displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append(String(localized: "Display name cannot be empty"))
        }

        if apiEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append(String(localized: "API endpoint cannot be empty"))
        } else if !isValidURL(apiEndpoint) {
            errors.append(String(localized: "API endpoint must be a valid URL"))
        }

        if modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append(String(localized: "Model name cannot be empty"))
        }

        if customModels.contains(where: { $0.name == name && $0.id != excludingId }) {
            errors.append(String(localized: "A model with this name already exists"))
        }

        return errors
    }
    
    private func isValidURL(_ string: String) -> Bool {
        if let url = URL(string: string) {
            return url.scheme != nil && url.host != nil
        }
        return false
    }
} 
