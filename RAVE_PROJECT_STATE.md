# Rave Audio Mod — project state

Last updated: 2026-12-20

## User's fixed requirements
- Target app: Rave iOS 9.0.2897, bundle ID `io.rave`.
- Only supplied original is `/mnt/data/Rave-2897(1).ipa`; user has no source project.
- iPhone is not jailbroken.
- Software-only solution; no external audio hardware and no computer steps for the user.
- Goal: add an in-app soundboard whose audio is mixed into the microphone uplink so other Rave room participants hear it, plus adjustable microphone gain/booster.
- User can sign the resulting IPA with their own certificate. Never request their private signing key/certificate.
- Assistant should do all feasible development/build work and deliver the installable or signable IPA; user only installs/signs as agreed.
- Do not restart from basic IPA inspection or repeat questions already answered.

## GitHub build workspace
- Account: `ahsv6682`
- Repository: `ahsv6682/Tweak`
- Working branch: `rave-ios-audio`
- Workflow: `.github/workflows/rave-macos.yml`
- Workflow file now accepts a Dropbox shared URL as `ipa_url`, downloads the IPA on a GitHub-hosted `macos-15` runner, checks Xcode, unpacks and inspects app metadata/architecture, and uploads a short-lived inspection artifact.
- Latest workflow update commit: `5583014b7ad0c3ddeb0307c43c0f950439dfe910`
- Workflow URL: https://github.com/ahsv6682/Tweak/actions/workflows/rave-macos.yml

## Known technical findings (from prior inspection; revalidate before relying on them)
- App includes Flutter, WebRTC and Mediasoup components.
- Symbols/strings previously identified include `AUAudioUnitRTCAudioDevice`, `WebRTCServer`, `AVAudioEngine`, `AVAudioSourceNode`, and `RTCAudioSession`.
- These findings identify likely audio-path areas but do NOT prove the binary can be safely patched.

## Current exact status
- Repository and branch exist.
- macOS inspection workflow is committed and accepts Dropbox URL input.
- Workflow has NOT yet been dispatched/run.
- No Soundboard or Mic Booster code has been implemented.
- No modified IPA has been built or tested.
- No claim of successful audio injection should be made.

## Next action
1. Trigger the workflow for branch `rave-ios-audio` with the user's Dropbox URL:
   `https://www.dropbox.com/scl/fi/7gguz34pt0ow5a4t688ja/Rave-2897.ipa?rlkey=u9woh6r3da4bptdlaag3c0gsx&st=2ig3t9s2&dl=0`
   GitHub connector currently has no workflow-dispatch write action; if still unavailable, provide the exact workflow dispatch page and only the minimal user action needed on iPhone.
2. Inspect runner results and artifact.
3. Determine whether binary modification/injection is feasible; if not, state the precise blocker rather than repeating setup.
4. Implement and test a real audio mixer/gain change only if technically supportable; preserve original app and work on branch.
