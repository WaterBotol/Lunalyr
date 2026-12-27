import AppKit
import SwiftUI

/// The welcome's whole window: the step, and Back, the dots and Continue at
/// its foot. Steps slide sideways (a fade under Reduce Motion), and VoiceOver
/// moves to each new step's title.
///
///     OnboardingView(flow: OnboardingFlow(models: models, firstRun: true))
///         .lunalyrModels(models)
struct OnboardingView: View {
    @ObservedObject var flow: OnboardingFlow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The step on screen: it follows `flow.step` a moment later, once the
    /// outgoing step knows which way to leave.
    @State private var shown: OnboardingFlow.Step
    @State private var forward = true
    /// The glass logo opening is over the window (`WelcomeGlassOpening`).
    @State private var intro = false
    @AccessibilityFocusState private var focusedTitle: OnboardingFlow.Step?

    init(flow: OnboardingFlow) {
        self.flow = flow
        _shown = State(initialValue: flow.step)
    }

    var body: some View {
        // Fills the whole window, 640 x 540 (`LunalyrDesign.Layout.onboarding`),
        // which decides the size: a step's film runs under the see-through
        // title bar, whose close button sits over its corner.
        ZStack {
            VStack(spacing: 0) {
                ZStack {
                    step(shown)
                        .id(shown)
                        .transition(LunalyrDesign.Motion.transition(forward ? .trailing : .leading, reduceMotion: reduceMotion))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                OnboardingFooter(flow: flow, enabled: !intro)
            }
            .accessibilityHidden(intro)
            if intro, let url = WelcomeGlass.url {
                WelcomeGlassOpening(url: url, onFinish: finishIntro, skip: { endIntro(after: 0) })
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.studio(.window))
        .ignoresSafeArea()
        .tint(Color.studio(.accent))
        .onAppear(perform: appear)
        .onChange(of: flow.step) { old, new in
            // First the step on screen learns which way it will leave, then
            // it leaves: a transition is read from the view as last drawn.
            forward = (flow.steps.firstIndex(of: new) ?? 0) > (flow.steps.firstIndex(of: old) ?? 0)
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
        if WelcomeGlass.opensOnIntro(firstStep: flow.isFirstStep, reduceMotion: reduceMotion, alreadyPlayed: WelcomeGlass.played) {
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
        case .purpose: PurposeStep(flow: flow, focus: title)
        case .permissions: PermissionsStep(flow: flow, focus: title)
        case .look: LookStep(flow: flow, focus: title)
        case .discord: DiscordStep(flow: flow, focus: title)
        case .wallpaper: WallpaperStep(alone: flow.alone, focus: title)
        case .menuBar: MenuBarStep(alone: flow.alone, focus: title)
        }
    }
}

/// The foot of every step: Back, a dot for each step, and Continue (Done,
/// and Open Settings on the first run, on the last step).
struct OnboardingFooter: View {
    @ObservedObject var flow: OnboardingFlow
    /// Off under the opening: hidden, and its shortcuts don't fire.
    var enabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            OnboardingDots(flow: flow)
            HStack(spacing: 10) {
                if let previous = flow.previous {
                    Button("Back") { flow.back() }
                        .buttonStyle(SimpleButtonStyle())
                        .keyboardShortcut("[", modifiers: .command)
                        .help("Back to “\(previous.title)” (⌘[)")
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
                if flow.isLastStep {
                    if flow.firstRun {
                        Button("Open Settings") { flow.finish(.openSettings) }
                            .buttonStyle(SimpleButtonStyle())
                            .help("Close this and open Lunalyr’s Settings")
                            .transition(.opacity)
                    }
                    Button("Done") { flow.finish(.done) }
                        .buttonStyle(SimpleButtonStyle(main: true))
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Continue") { flow.advance() }
                        .buttonStyle(SimpleButtonStyle(main: true))
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0)
        .padding(.horizontal, WelcomeLayout.side)
        .padding(.top, 10)
        .padding(.bottom, 20)
        // Back and Open Settings fade in and out with the step.
        .animation(LunalyrDesign.Motion.animation(LunalyrDesign.Motion.quick, reduceMotion: reduceMotion), value: flow.step)
    }
}

/// A dot for each step, the one on screen in the accent. One element to
/// VoiceOver: "Step 2 of 5".
struct OnboardingDots: View {
    @ObservedObject var flow: OnboardingFlow

    var body: some View {
        HStack(spacing: 7) {
            ForEach(flow.steps) { step in
                Circle()
                    .fill(step == flow.step ? Color.studio(.accent) : Color.studio(.ink).opacity(0.18))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(flow.position)
        .accessibilityValue(flow.step.title)
    }
}
