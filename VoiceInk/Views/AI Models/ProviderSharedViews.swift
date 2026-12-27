import Accessibility
import SwiftUI
import AppKit

struct ProviderBrandIcon: View {
    let descriptor: ProviderDescriptor
    let fallbackSystemImage: String
    let isSelected: Bool
    let size: CGFloat
    let iconSize: CGFloat

    private var hasBrandAsset: Bool {
        descriptor.brandAssetName != nil
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: max(7, size * 0.25))
                .fill(backgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: max(7, size * 0.25))
                        .stroke(borderColor, lineWidth: 1)
                )

            if let assetName = descriptor.brandAssetName {
                Image(assetName)
                    .resizable()
                    .renderingMode(.original)
                    .scaledToFit()
                    .padding(size * 0.24)
            } else {
                Image(systemName: fallbackSystemImage)
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle(isSelected ? AppTheme.Accent.primary : Color.secondary)
            }
        }
        .frame(width: size, height: size)
    }

    private var backgroundColor: Color {
        if hasBrandAsset {
            return Color.white.opacity(isSelected ? 0.96 : 0.9)
        }
        return AppTheme.Surface.control
    }

    private var borderColor: Color {
        if isSelected {
            return AppTheme.Accent.border
        }
        return AppTheme.Border.control.opacity(hasBrandAsset ? 0.45 : 0.2)
    }
}

struct ProviderSectionHeader: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ProviderConfigurationGroup<Content: View>: View {
    let title: LocalizedStringKey
    let content: () -> Content

    init(title: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            content()
        }
    }
}

struct ProviderModelListSection<Content: View>: View {
    let title: LocalizedStringKey
    let content: () -> Content

    init(title: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(ProviderSurface(cornerRadius: 10))
        }
    }
}

struct ProviderSurface: View {
    var isActive: Bool = false
    var cornerRadius: CGFloat = 10

    var body: some View {
        AppMaterialCardBackground(isSelected: isActive, cornerRadius: cornerRadius)
    }
}

/// One transcription key on its way from the text field to Keychain. Setup and Model
/// Catalog share it, so both treat a key as ready only after the provider accepted it and
/// Keychain kept it. — Claude Opus 5.6
@MainActor
final class TranscriptionKeySetup: ObservableObject {
    typealias Check = @MainActor (any CloudProvider, String) async -> (isValid: Bool, errorMessage: String?)
    typealias Save = @MainActor (_ key: String, _ provider: String) -> Bool

    @Published var draft = "" {
        didSet {
            if draft != oldValue {
                attempt = nil
                isChecking = false
                problem = nil
            }
        }
    }
    @Published private(set) var isChecking = false
    @Published private(set) var problem: String?

    private var attempt: UUID?
    private let check: Check
    private let save: Save

    init(
        check: @escaping Check = { provider, key in await provider.verifyAPIKey(key) },
        save: @escaping Save = { key, provider in
            APIKeyManager.shared.saveAPIKey(key, forProvider: provider)
        }
    ) {
        self.check = check
        self.save = save
    }

    var canSubmit: Bool {
        !isChecking && !trimmedDraft.isEmpty
    }

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Returns true only when this exact key works and is saved.
    func submit(for provider: any CloudProvider) async -> Bool {
        guard canSubmit, !Task.isCancelled else { return false }
        let key = trimmedDraft
        let ticket = UUID()
        attempt = ticket
        isChecking = true
        problem = nil

        let result = await check(provider, key)

        // The user switched model or left while the provider was answering. Saving now
        // would put a key they walked away from into use.
        guard attempt == ticket else { return false }
        attempt = nil
        isChecking = false

        guard !Task.isCancelled else { return false }
        guard result.isValid else {
            // Even partial or escaped keys can appear in a provider's error.
            // Only show and announce our own message. — GPT-6.3 Astra
            problem = String(format: String(localized: "Couldn’t verify your %@ API key. Check the key and your connection, then try again."), provider.providerKey)
            return false
        }
        guard save(key, provider.providerKey) else {
            problem = String(localized: "Couldn’t save this key in macOS Keychain. Try again.")
            return false
        }
        draft = ""
        return true
    }

    func reset() {
        attempt = nil
        isChecking = false
        draft = ""
        problem = nil
    }
}

/// Key field, matching "get a key" link and feedback for one recommended model.
struct TranscriptionKeyEntry: View {
    @ObservedObject var setup: TranscriptionKeySetup
    let choice: RecommendedVoiceModel
    let saveTitle: LocalizedStringKey
    let onSaved: () -> Void

    private var providerName: String { choice.provider.providerKey }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(choice.keyHelp)
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let url = choice.descriptor.apiConsoleURL {
                    Link(destination: url) {
                        HStack(spacing: 4) {
                            Text(String(format: String(localized: "Get %@ API key"), providerName))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9, weight: .bold))
                                .accessibilityHidden(true)
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.Accent.primary)
                        .fixedSize()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SurfActionStyle())
                    .help(url.host() ?? "")
                }
            }

            HStack(spacing: 8) {
                SecureField(
                    String(format: String(localized: "Paste your %@ API key"), providerName),
                    text: $setup.draft
                )
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .disabled(setup.isChecking)
                .onSubmit(submit)
                .accessibilityIdentifier("models.transcriptionKey")

                Button(action: submit) {
                    HStack(spacing: 6) {
                        if setup.isChecking {
                            ProgressView().controlSize(.small)
                        }
                        Text(setup.isChecking ? LocalizedStringKey("Checking…") : saveTitle)
                    }
                    .modifier(VoiceModelActionLabel(isProminent: setup.canSubmit))
                }
                .buttonStyle(SurfActionStyle())
                .disabled(!setup.canSubmit)
            }

            if let problem = setup.problem {
                Label(problem, systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.Status.error)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("Saved in macOS Keychain after verification.", systemImage: "lock.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.Text.secondary)
            }
        }
        .onChange(of: setup.problem) { _, problem in
            guard let problem else { return }
            AccessibilityNotification.Announcement(problem).post()
        }
    }

    private func submit() {
        let provider = choice.provider
        Task { @MainActor in
            if await setup.submit(for: provider) { onSaved() }
        }
    }
}

/// Matches the capsule buttons on the other model cards.
struct VoiceModelActionLabel: ViewModifier {
    let isProminent: Bool

    func body(content: Content) -> some View {
        content
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isProminent ? AppTheme.Action.primaryForeground : AppTheme.Text.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(isProminent ? AppTheme.Action.primaryFill : AppTheme.Surface.controlActive))
            .fixedSize()
            .contentShape(Capsule())
    }
}

struct RecommendedModelPill: View {
    var title: LocalizedStringKey = "Recommended"

    var body: some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(AppTheme.Surf.lagoon)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(AppTheme.Surf.lagoon.opacity(0.13)))
            .fixedSize()
    }
}

/// A warm edge for the one card that needs a key. Nothing flashes or loops.
struct KeyAttentionEdge: View {
    var cornerRadius: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .strokeBorder(AppTheme.Status.warningStrong.opacity(0.75), lineWidth: 1.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct ProviderStatusBadge: View {
    let title: LocalizedStringKey
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)

            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
