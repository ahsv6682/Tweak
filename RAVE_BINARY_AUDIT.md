# Rave iOS Audio Modification — Binary Audit

Date: 2026-12-20
Target: Rave 9.0.2897 (bundle ID: io.rave)
Input IPA: Rave-2897(1).ipa

## Confirmed from the supplied IPA
- App executable: `Rave`
- Executable format: Mach-O 64-bit ARM64
- Flutter app bundle exists at `Frameworks/App.framework/flutter_assets`.
- Embedded frameworks include `WebRTC.framework` and `Mediasoup.framework`.
- The app binary contains audio-device symbols/strings including `AUAudioUnitRTCAudioDevice`, `RTCAudioSession`, `AVAudioUnit`, and audio-unit lifecycle messages.
- The app binary also contains a source-path string `Rave/AUAudioUnitRTCAudioDevice.swift`.
- The Flutter asset directory currently exposes compiled asset manifests and fonts/shaders, not the original Dart source code.
- No soundboard implementation was found by a filename scan of the app bundle.

## Engineering implications
1. The likely microphone uplink path is the native WebRTC audio device / audio-unit capture path, not a simple Flutter audio playback widget.
2. Playing a sound locally is not sufficient: the sound must be mixed into the captured audio before WebRTC/Mediasoup publishes it.
3. A reliable implementation requires an iOS-native audio capture/mixing change and a control surface for sound selection and gain.
4. A gain control must include a limiter/clipping protection; an unbounded gain setting cannot produce unlimited clean output.
5. The shipped IPA contains compiled ARM64 code. This audit does not establish that a safe binary-only patch is feasible.

## Current blockers and honest status
- This is an audit only. No source patch, rebuilt app, modified IPA, or device test has been produced.
- The GitHub Actions workflow currently performs inspection only; it does not modify or sign the app.
- The workflow must be run on a macOS runner to perform the next full native build investigation. The current GitHub connector can read workflow runs and artifacts but does not expose a workflow-dispatch action.
- Do not treat this report as proof that the requested features are implemented.

## Next technical work
- Obtain the inspection artifact from the macOS workflow.
- Identify the exact audio-device implementation and the available public APIs in the embedded WebRTC framework.
- Determine whether the native audio device can be extended/replaced without rebuilding the proprietary app from unavailable source.
- If a source-level rebuild is not possible, document that limitation before attempting any risky binary modification.
