import AppKit
import SwiftUI

/// Onboarding's whole window, always dark: the step (its picture and page),
/// the progress segments along the top, and Back and Continue at the foot.
/// Steps slide sideways (a fade under Reduce Motion), and VoiceOver moves to
/// each new step's title.
///
///     OnboardingView(flow: OnboardingFlow(models: models, firstRun: true),
///                    previewDisplay: SettingsPreviewDisplay())
///         .lunalyrModels(models)
struct OnboardingView: View {
    @ObservedObject var flow: OnboardingFlow
    /// The desktop the look step's live preview is shaped like.
    @ObservedObject var previewDisplay: SettingsPreviewDisplay
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The step on screen: it follows `flow.step` a moment later, once the
    /// outgoing step knows which way to leave.
    @State private var shown: OnboardingFlow.Step
    @State private var forward = true
    /// The glass logo opening is over the window (`WelcomeGlassOpening`).
    @State private var intro = false
    @AccessibilityFocusState private var focusedTitle: OnboardingFlow.Step?

    init(flow: OnboardingFlow, previewDisplay: SettingsPreviewDisplay) {
        self.flow = flow
        self.previewDisplay = previewDisplay
        _shown = State(initialValue: flow.step)
    }

    var body: some View {
        // Fills the whole window, 640 x 540 (`LunalyrDesign.Layout.onboarding`),
        // which decides the size: each step's picture runs under the
        // see-through title bar, whose close button sits over its corner.
        ZStack {
            VStack(spacing: 0) {
                ZStack {
                    step(shown)
                        .id(shown)
                        .transition(LunalyrDesign.Motion.transition(forward ? .trailing : .leading, reduceMotion: reduceMotion))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .overlay(alignment: .top) {
                    OnboardingProgress(current: flow.step)
                        .padding(.top, 13)
                }
                OnboardingFooter(flow: flow, enabled: !intro)
            }
            .accessibilityHidden(intro)
            if intro, let url = WelcomeGlass.url {
                WelcomeGlassOpening(url: url, onFinish: finishIntro, skip: { endIntro(after: 0) })
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Onstage.ground)
        .ignoresSafeArea()
        // Dark whatever the system appearance, with one accent: peach.
        .environment(\.colorScheme, .dark)
        .background(OnstageDarkWindow())
        .tint(Onstage.accent)
        .onAppear(perform: appear)
        .onChange(of: flow.step) { old, new in
            // First the step on screen learns which way it will leave, then
            // it leaves: a transition is read from the view as last drawn.
            forward = new > old
            DispatchQueue.main.async {
                // VoiceOver moves to the new title once the step has settled.
                withAnimation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.standard, reduceMotion: reduceMotion),
                              completionCriteria: .logicallyComplete) {
                    shown = flow.step
                } completion: {
                    focusedTitle = shown
                }
            }
        }
    }

    /// Opens on the glass logo the first time in a launch; otherwise
    /// VoiceOver starts on the first step's title, as on every later one.
    private func appear() {
        if WelcomeGlass.opensOnIntro(step: flow.step, reduceMotion: reduceMotion, alreadyPlayed: WelcomeGlass.played) {
            WelcomeGlass.played = true
            intro = true
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focusedTitle = shown }
        }
    }

    /// The video ended: its last frame (the plain logo) holds a moment.
    private func finishIntro() {
        endIntro(after: WelcomeGlass.hold)
    }

    /// Cross-fades from the opening into the welcome, then VoiceOver lands
    /// on its title.
    private func endIntro(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard intro else { return }
            withAnimation(.easeInOut(duration: WelcomeGlass.fade), completionCriteria: .logicallyComplete) {
                intro = false
            } completion: {
                focusedTitle = shown
            }
        }
    }

    @ViewBuilder private func step(_ step: OnboardingFlow.Step) -> some View {
        let title = $focusedTitle
        switch step {
        case .welcome: WelcomeStep(focus: title)
        case .music: MusicStep(flow: flow, focus: title)
        case .sound: SoundStep(flow: flow, focus: title)
        case .look: LookStep(flow: flow, previewDisplay: previewDisplay, focus: title)
        case .lyrics: LyricsStep(flow: flow, focus: title)
        case .karaoke: KaraokeStep(flow: flow, focus: title)
        case .extras: ExtrasStep(flow: flow, focus: title)
        }
    }
}

/// The foot of every step: Back and Continue (Done and Open Settings on
/// the last step), at the trailing edge.
struct OnboardingFooter: View {
    @ObservedObject var flow: OnboardingFlow
    /// Off under the opening: hidden, and its shortcuts don't fire.
    var enabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            if flow.canGoBack {
                Button("Back") { flow.back() }
                    .buttonStyle(OnstageTextButtonStyle())
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Back to \(OnboardingFlow.Step(rawValue: flow.step.rawValue - 1)?.title ?? "the last step") (⌘[)")
                    .transition(.opacity)
            }
            if flow.isLastStep {
                if flow.firstRun {
                    Button("Done") { flow.finish(.done) }
                        .buttonStyle(OnstageTextButtonStyle())
                        .help("Close and leave Lunalyr in the menu bar")
                        .transition(.opacity)
                    Button("Open Settings") { flow.finish(.openSettings) }
                        .buttonStyle(OnstagePillStyle())
                        .keyboardShortcut(.defaultAction)
                        .help(OnboardingCopy.doneFirstRun)
                        .transition(.opacity)
                } else {
                    Button("Done") { flow.finish(.done) }
                        .buttonStyle(OnstagePillStyle())
                        .keyboardShortcut(.defaultAction)
                        .help(OnboardingCopy.doneAgain)
                }
            } else {
                Button("Continue") { flow.advance() }
                    .buttonStyle(OnstagePillStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0)
        .padding(.horizontal, Onstage.side)
        .padding(.top, 10)
        .padding(.bottom, 22)
        .background(Onstage.ground)
        // Back, Done and Open Settings fade in and out with the step.
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion), value: flow.step)
    }
}

/// A thin segment per step along the top, those reached lit in peach,
/// clear of the close button. One element to VoiceOver: "Step 2 of 7".
struct OnboardingProgress: View {
    let current: OnboardingFlow.Step
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(OnboardingFlow.Step.allCases) { step in
                Capsule()
                    .fill(step <= current ? Onstage.accent : Onstage.unlit)
                    .frame(width: Onstage.segment.width, height: Onstage.segment.height)
            }
        }
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.standard, reduceMotion: reduceMotion), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(current.position)
        .accessibilityValue(current.title)
    }
}

/// Continue: black SF Pro Expanded on a peach capsule.
struct OnstagePillStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold).width(.expanded))
            .foregroundStyle(.black)
            .padding(.horizontal, 20)
            .frame(minWidth: 112, minHeight: 34)
            .background(Capsule().fill(Onstage.accent))
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Capsule())
    }
}

/// Back and Done: quiet words that brighten while pressed.
struct OnstageTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(configuration.isPressed ? Onstage.ink : Onstage.ink2)
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .contentShape(Rectangle())
    }
}
