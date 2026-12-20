# Rave iOS Audio Modification — Binary Audit

Date: 2026-12-20
Target: Rave 9.0.2897 (bundle ID: io.rave)
Input IPA: `Rave-2897(1).ipa` (148,861,935 bytes; approximately 142 MiB)

## Confirmed bundle metadata
- App executable: `Rave`
- Executable format: Mach-O 64-bit ARM64
- MinimumOSVersion: `18.6`
- Main executable size: approximately 135 MiB
- Flutter app bundle exists at `Frameworks/App.framework`.
- Embedded frameworks include `Flutter.framework`, `WebRTC.framework`, `Mediasoup.framework`, `RaveSharedDependencies.framework`, `SharedModule.framework`, and `RaveFFmpeg.framework`.

## Audio-path symbol/string evidence
The main executable contains:
- `AUAudioUnitRTCAudioDevice`
- `Rave/AUAudioUnitRTCAudioDevice.swift`
- `Rave/WebRTCServer.swift`
- `AVAudioEngine`
- `AVAudioSourceNode`
- `RTCAudioSession`
- `WebRTCServer`

The Flutter asset directory contains compiled assets rather than the original Dart project source. No soundboard implementation was identified by the app-bundle filename scan.

## Engineering implications
1. The likely microphone uplink path is the native WebRTC audio capture path, not a simple Flutter playback widget.
2. Local playback alone is insufficient: soundboard audio must be mixed into the captured audio before WebRTC/Mediasoup publishes it.
3. A reliable implementation requires identifying the exact capture/track path and adding a native mixer plus a control surface.
4. Gain needs clipping protection/limiting; unlimited clean gain is not physically possible.
5. The presence of these symbols identifies likely investigation points; it does not prove binary-only patching is feasible.

## Current blockers and honest status
- This is an audit only. No source patch, rebuilt app, modified IPA, or device test has been produced.
- The GitHub Actions workflow currently performs inspection only; it does not modify or sign the app.
- The supplied IPA contains compiled ARM64 code, not the original Swift/Dart source project.
- The workflow must be run on macOS to continue native build investigation. The connected GitHub tools currently do not expose a workflow-dispatch operation.

## Next technical work
- Run the existing macOS inspection workflow and retrieve its artifact.
- Inspect the exact audio-device implementation and APIs exposed by the embedded WebRTC framework.
- Determine whether the native audio device can be extended/replaced without rebuilding the proprietary app from unavailable source.
- If source-level rebuild is impossible, document the exact limitation before attempting any risky binary modification.

Do not treat this report as proof that either requested feature is implemented.
