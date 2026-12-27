import SwiftUI
import AppKit

struct OnboardingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var hasCompletedOnboardingV2: Bool
    var onNeedsModel: () -> Void = {}
    @EnvironmentObject var transcriptionModelManager: TranscriptionModelManager
    @EnvironmentObject var fluidAudioModelManager: FluidAudioModelManager
    @EnvironmentObject var aiService: AIService
    @EnvironmentObject var enhancementService: AIEnhancementService
    @StateObject private var coordinator = OnboardingCoordinator()
    @State private var isShowingSkipOnboardingConfirmation = false

    let contentMaxWidth: CGFloat = 560

    var body: some View {
        let isVoiceModelReady = transcriptionModelManager.isCurrentModelUsable

        ZStack(alignment: .bottomLeading) {
            OnboardingBackground(stage: coordinator.stage)

            Group {
                switch coordinator.stage {
                case .permissions:
                    OnboardingPermissionsScreen(
                        contentMaxWidth: contentMaxWidth,
                        isComplete: coordinator.requiredPermissionsGranted,
                        activePermission: coordinator.activePermission,
                        hasRequestedScreenRecording: coordinator.hasRequestedScreenRecording,
                        stepNumber: { coordinator.permissions.stepNumber(for: $0) },
                        status: { coordinator.permissions.status(for: $0) },
                        isLocked: { coordinator.permissions.isLocked($0) },
                        actionTitle: { coordinator.permissions.actionTitle(for: $0) },
                        onSelect: coordinator.permissions.setActivePermission,
                        onAction: coordinator.permissions.performAction,
                        onQuit: {
                            NSApplication.shared.terminate(nil)
                        },
                        onRecheck: coordinator.permissions.refreshPermissionStatuses,
                        onContinue: coordinator.flow.goToMicrophoneStep
                    )
                        .transition(.opacity)
                case .microphone:
                    OnboardingMicrophoneScreen(
                        contentMaxWidth: contentMaxWidth,
                        onBack: coordinator.flow.goToPermissionsStep,
                        onContinue: coordinator.flow.goToModelStep
                    )
                        .transition(.opacity)
                case .model:
                    OnboardingModelScreen(
                        contentMaxWidth: contentMaxWidth,
                        options: coordinator.voiceModelOptions(
                            currentModelName: transcriptionModelManager.currentTranscriptionModel?.name
                        ),
                        selectedName: coordinator.highlightedVoiceModel(
                            currentModelName: transcriptionModelManager.currentTranscriptionModel?.name
                        ),
                        offlineModel: coordinator.offlineModel,
                        isDownloading: coordinator.offlineModel.map {
                            fluidAudioModelManager.isFluidAudioModelDownloading($0)
                        } ?? false,
                        downloadStatus: coordinator.offlineModel.flatMap {
                            fluidAudioModelManager.downloadStatus(for: $0)
                        },
                        onSelect: { coordinator.storedVoiceModel = $0 },
                        onDownload: {
                            coordinator.flow.downloadTranscriptionModel(
                                $0,
                                modelManager: fluidAudioModelManager
                            )
                        },
                        onBack: coordinator.flow.goToMicrophoneStep,
                        onContinue: {
                            coordinator.flow.confirmVoiceModel(using: transcriptionModelManager)
                        }
                    )
                        .transition(.opacity)
                case .api:
                    OnboardingAPIScreen(
                        aiService: aiService,
                        contentMaxWidth: contentMaxWidth,
                        providerOptions: coordinator.onboardingProviderOptions,
                        selectedProvider: coordinator.selectedOnboardingProviderBinding(aiService: aiService),
                        usesAIActions: Binding(
                            get: { coordinator.usesAIActions },
                            set: { coordinator.flow.setUsesAIActions($0, aiService: aiService) }
                        ),
                        canContinue: coordinator.isReadyForExperience(isVoiceModelReady: isVoiceModelReady),
                        onVerificationChanged: coordinator.flow.refreshAPIVerification,
                        onBack: coordinator.flow.goBackToModelStep,
                        onContinue: {
                            coordinator.flow.goToExperienceStep(
                                isVoiceModelReady: isVoiceModelReady,
                                enhancementService: enhancementService
                            )
                        }
                    )
                        .transition(.opacity)
                case .experience:
                    OnboardingExperienceScreen(
                        step: coordinator.experienceStep,
                        isInIntroPhase: coordinator.isShowingExperienceIntroPhase,
                        shortcutAction: coordinator.experienceShortcutAction,
                        hasShortcut: coordinator.hasExperienceModeShortcut,
                        text: coordinator.currentExperienceText,
                        isLastStep: coordinator.isLastExperienceStep,
                        isReady: coordinator.isCurrentExperienceReady(
                            isVoiceModelReady: isVoiceModelReady
                        ),
                        isComplete: coordinator.isCurrentExperienceComplete,
                        onBackFromIntro: {
                            coordinator.flow.goToPreviousExperienceStep(enhancementService: enhancementService)
                        },
                        onContinueIntro: coordinator.flow.goToExperiencePracticePhase,
                        onBackFromPractice: {
                            coordinator.flow.goBackFromExperiencePractice(enhancementService: enhancementService)
                        },
                        onAdvance: {
                            coordinator.flow.advanceExperienceStep(
                                isVoiceModelReady: isVoiceModelReady,
                                enhancementService: enhancementService
                            )
                        },
                        onShortcutChanged: {
                            coordinator.flow.refreshExperienceModeState(enhancementService: enhancementService)
                        },
                        onAppear: coordinator.flow.activateExperienceModeForDemo
                    )
                        .transition(.opacity)
                case .contextAwareness:
                    OnboardingContextAwarenessScreen(
                        contentMaxWidth: contentMaxWidth,
                        onBack: {
                            coordinator.flow.goToPreviousContextAwarenessStep(
                                enhancementService: enhancementService
                            )
                        },
                        onContinue: {
                            coordinator.flow.continueFromContextAwarenessStep(
                                enhancementService: enhancementService
                            )
                        }
                    )
                        .transition(.opacity)
                case .trust:
                    OnboardingTrustScreen(
                        contentMaxWidth: contentMaxWidth,
                        onBack: {
                            coordinator.flow.goToPreviousTrustStep(
                                isVoiceModelReady: isVoiceModelReady,
                                enhancementService: enhancementService
                            )
                        },
                        onContinue: {
                            coordinator.flow.completeOnboarding(
                                isVoiceModelReady: isVoiceModelReady
                            ) {
                                hasCompletedOnboardingV2 = true
                            }
                        }
                    )
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            OnboardingProgressBadge(
                currentStep: coordinator.currentStepNumber,
                totalSteps: coordinator.totalStepCount
            )
            .padding(.leading, 28)
            .padding(.bottom, 26)
            .allowsHitTesting(false)

            if shouldShowSkipOnboardingButton {
                skipOnboardingButton
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 22)
                    .padding(.trailing, 28)
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 820, minHeight: 680)
        .surfWindowStyle()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: coordinator.stage)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: shouldShowSkipOnboardingButton)
        .alert("Skip setup?", isPresented: $isShowingSkipOnboardingConfirmation) {
            Button("Keep going", role: .cancel) { }
            Button("Skip setup", role: .destructive, action: skipSetup)
        } message: {
            Text(isVoiceModelReady
                ? LocalizedStringKey("Your voice model is ready. You can change everything else later.")
                : LocalizedStringKey("You still need a voice model. Model Catalog will open so you can add a key or go offline."))
        }
        .onAppear {
            coordinator.flow.ensureDefaultOnboardingProvider()
            coordinator.permissions.refreshPermissionStatuses()
            coordinator.flow.refreshAPIVerification()
            coordinator.flow.refreshExperienceModeState(enhancementService: enhancementService)
            coordinator.flow.reconcileStage(
                isVoiceModelReady: isVoiceModelReady,
                enhancementService: enhancementService
            )
        }
        .onDisappear {
            coordinator.permissions.cancelRefreshTask()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            coordinator.permissions.refreshPermissionStatuses()
            coordinator.flow.reconcileStage(
                isVoiceModelReady: isVoiceModelReady,
                enhancementService: enhancementService
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .aiProviderKeyChanged)) { _ in
            coordinator.flow.refreshAPIVerification()
        }
        .onReceive(NotificationCenter.default.publisher(for: ShortcutStore.shortcutDidChange)) { notification in
            guard let action = notification.object as? ShortcutAction,
                  action == coordinator.experienceShortcutAction else {
                return
            }

            coordinator.flow.refreshExperienceModeState(enhancementService: enhancementService)
        }
        .onReceive(NotificationCenter.default.publisher(for: .modeConfigurationsDidChange)) { _ in
            coordinator.flow.refreshExperienceModeState(enhancementService: enhancementService)
        }
        .onChange(of: coordinator.stage) { _, _ in
            coordinator.flow.activateExperienceModeForDemo()
            coordinator.flow.refreshExperienceModeState(enhancementService: enhancementService)
        }
    }

    // Skipping leaves the model choice alone, so nothing is picked on someone's behalf. If
    // they have none yet, land on the page that fixes it instead of an empty History.
    private func skipSetup() {
        if !transcriptionModelManager.isCurrentModelUsable { onNeedsModel() }
        coordinator.flow.skipOnboarding { hasCompletedOnboardingV2 = true }
    }

    private var shouldShowSkipOnboardingButton: Bool {
        coordinator.requiredPermissionsGranted && coordinator.stage != .permissions
    }

    private var skipOnboardingButton: some View {
        Button {
            isShowingSkipOnboardingConfirmation = true
        } label: {
            Text("Skip")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(AppTheme.Text.secondary)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(
                    Capsule()
                        .fill(AppTheme.Surface.control.opacity(0.55))
                )
        }
        .buttonStyle(SurfActionStyle())
        .help("Skip onboarding")
    }
}

#Preview {
    OnboardingView(hasCompletedOnboardingV2: .constant(false))
}
