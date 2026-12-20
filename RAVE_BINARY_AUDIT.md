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


## Separate kick / block / reconnect investigation (2026-12-20)

Static string inspection of the supplied ARM64 executable found these distinct markers:

- `Rave/WebRTCServer.swift` and `on event, KICKED`: a room-level kicked event is handled in the WebRTC server layer.
- `SOCKET_CLOSED`, `DISCONNECTED`, `CLIENT_PING_TIMEOUT`: transport/disconnection paths are separately represented.
- Reconnect-path messages include `Already reconnecting, retry loop is active`, `reconnectServer no token`, `Reconnect succeeded after`, and `Failed to join room`.
- Authentication has separate `403 ban on auth endpoint` and `403 ban detected mid-session` markers, plus `AuthManager.swift` and ban-appeal components.
- Shared UI string metadata includes `KickedAfterBlock`, `KickedMessage`, and `kickedChatMessage`, indicating a distinct user-block-related UI path exists.

### What this establishes — and what it does not

The executable distinguishes at least three concepts in its compiled strings: room kick events, connection/reconnect failures, and authentication ban handling. It also contains a separate block-related “kicked after block” UI string. This makes it unsafe to assume that changing accounts should clear every kick-related state, or that the displayed “Kicked” state necessarily represents an account ban.

String evidence alone does not reveal the conditions or server payloads that select each path. It does not establish whether the user's current symptom is stale local state, a room-level host decision, a block-related restriction, or a fresh server-side denial. No authorization checks have been altered, and no kick/ban response is being suppressed.

### Safe next diagnostic boundary

A legitimate fix can address stale local presentation or recover from transient socket loss only after the server accepts a fresh join. A fresh server denial must remain authoritative. The current binary-only inspection has not yet identified a safe patch point or produced a modified IPA.


## ARM64 string-reference mapping

A second pass mapped literal-string addresses to ARM64 code references in the main executable (Mach-O image base `0x100000000`). The relevant code-reference sites are:

| Literal | Code reference VA |
|---|---:|
| `on event, KICKED` | `0x100C8D224` |
| `on event, SOCKET_CLOSED` | `0x100C8D0FC` |
| `CLIENT_PING_TIMEOUT` | `0x100C8CED4` |
| `reconnectServer no token` | `0x100C8143C` and `0x100C81AAC` |
| `Failed to join room` | `0x100C7C968` and `0x100C7CD34` |
| `403 ban on auth endpoint` | `0x1001FB528` |

These are references to the literal strings, not yet proven function boundaries or full control-flow reconstructions. The three WebRTC event strings are clustered in the same native code region, which supports investigating the room event state machine as a next step. The authentication 403 marker is referenced from a separate region, consistent with its distinct authentication path.

A full semantic interpretation still requires reliable ARM64 function-level disassembly and control-flow analysis. No patch has been made.


## Follow-up disassembly/tooling pass (2026-12-20)

The original IPA was re-extracted into the current analysis environment and independently confirmed:
- `Rave` is a 135 MiB ARM64 Mach-O executable.
- `llvm-objdump --macho --private-headers` parses the Mach-O load commands and confirms the executable text segment.
- `llvm-objdump --macho --syms` exposes a limited set of retained symbols (including unrelated MediaPipe/C++ symbols), but no usable Swift symbols for `WebRTCServer`, `AuthenticationRetrier`, or the reconnect methods were found by name.
- The literal strings for `KICKED`, socket closure, reconnect, and 403 authentication handling are present at the previously recorded file offsets.

A targeted `llvm-objdump` disassembly-range attempt did not honor the requested start address for this Mach-O input in the current Linux toolchain; its output began at the start of `__text`. Therefore no new function-level control-flow claim is made from that attempt. This pass validates the executable/tooling facts, but does not identify a safe patch point. Continue with a Mach-O-aware cross-reference/disassembler workflow on macOS or a tool that correctly supports ARM64 Mach-O address ranges before proposing code changes.


## ARM64 control-flow follow-up (2026-12-20)

A small temporary Mach-O object wrapper was generated around selected executable text ranges so the available disassembler could decode the requested address windows. This allowed inspection of the actual instructions around the recorded string references without modifying the IPA.

### Room event handling region

The relevant event references fall in one compact region around `0x100C8CEA0–0x100C8D3B0`:
- `CLIENT_PING_TIMEOUT` is referenced at `0x100C8CED4`.
- `SOCKET_CLOSED` is referenced at `0x100C8D0FC`.
- `KICKED` is referenced at `0x100C8D224`.

In the same region, the code constructs the ASCII event value `kicked` and compares it with a value stored in the current object before reaching the `on event, KICKED` logging/callback setup. The socket-close and ping-timeout literals are referenced from nearby branches in this same state-machine region. This confirms that these events are not merely unrelated strings elsewhere in the executable; they participate in a common compiled WebRTC event-handling area.

The disassembly also shows state checks and callback/task setup around the KICKED log. It does not, by itself, establish whether the resulting callback is a local UI update, room teardown, or a server authorization decision. No branch was changed and no KICKED response was suppressed.

### Reconnect no-token region

The two `reconnectServer no token` references (`0x100C8143C` and `0x100C81AAC`) occur in repeated portions of a larger compiled async/state-machine function beginning near `0x100C80EE8`. After the log reference, the code reads an optional field and follows distinct null/non-null paths; the null path constructs/stores an error-like value, while the non-null path proceeds into subsequent reconnect work. The duplicated instruction sequences are consistent with multiple async continuation/state-machine paths, not evidence of two separate user-facing features.

This inspection does not prove that the no-token branch is the user's symptom, nor that changing its behavior would be safe. A missing authentication/session token must not be bypassed.

### Tooling result and remaining blocker

The function-start table in the Mach-O executable was successfully parsed (484,386 recorded starts), and exact text slices around the event/reconnect references were disassembled through temporary object wrappers. Swift method names remain stripped/unavailable, so the surrounding functions cannot yet be mapped reliably to source-level method names. The IPA remains byte-for-byte unmodified. No modified IPA has been built or tested.


## Kick-request/API constant follow-up (2026-12-20)

A fresh string-table pass found additional kick-specific metadata in the main executable:

- `KICK_PATH` appears at two string-table offsets (`0x6AE7802` and `0x6CFD4E2`).
- The second occurrence is grouped in the same constant-name cluster as `FRIENDSHIP_STATUS_PATH`, `FRIENDSHIP_COUNT_PATH`, `UNFRIEND_PATH`, `BLOCKED_PATH`, `CONTACT_LIST_PATH`, `REPORT_PATH`, `LEAVE_PATH`, and other room/API-related keys.
- `LEAVE_PATH` is adjacent to `KICK_PATH` in that cluster.
- The Objective-C selector string `userKickedFromRoom:` is also present at string-table offset `0x6CB1B67`.
- The binary contains the request-side log strings `Successfully sent kick request`, `Kick request failed`, and the validation message `Cannot kick user because user.id is not an integer! user.id:`.

### Interpretation and limits

This strengthens the evidence that the app has a distinct outgoing kick-request path, separate from the incoming WebRTC `KICKED` event handler and from authentication 403/ban handling. The selector `userKickedFromRoom:` is a useful callback/notification investigation target, but its mere presence does not prove which class implements it or whether it is called by the WebRTC event handler. Likewise, `KICK_PATH` and `LEAVE_PATH` are constant identifiers; the actual resolved URL, HTTP method, request payload, and authorization checks have not yet been recovered.

No request was sent, no authorization behavior was changed, and no binary patch was made. The next safe reverse-engineering step is to map references to the `KICK_PATH`, `LEAVE_PATH`, and `userKickedFromRoom:` metadata and determine whether the callback is only presentation/cleanup or part of room membership state handling. Any fresh server-side denial must remain authoritative.


## Refined KICKED branch and metadata classification (2026-12-20)

A direct read of the decoded event-state-machine slice (`0x100C8D000–0x100C8D3B0`) clarifies the branch around the incoming room event:

- The code materializes the ASCII value `kicked` in a register and compares it with the event value held in the current state object.
- A matching event proceeds through an additional comparison involving another object/state value. One branch calls a shared helper and tests its boolean-like result before continuing; a failed check branches away from the KICKED log/callback path.
- The accepted path reaches the `on event, KICKED` log setup at `0x100C8D224`, then reads a field from the current object and prepares an async callback/task context. A null field follows a different continuation from the non-null path.
- The slice later contains a dynamic/indirect method invocation with boolean-like arguments, but the target implementation is not resolved from the stripped binary. It would be speculation to label that invocation as a leave-room call.

The two `KICK_PATH` occurrences have different metadata roles: one is in `__objc_methname`, and one is in `__swift5_reflstr`; `LEAVE_PATH` has the same paired pattern. The `userKickedFromRoom:` text is in `__objc_methname`. This confirms these identifiers/selectors are embedded in runtime metadata/string pools, but does not yet establish a direct code xref, concrete API URL, or a call relationship between the selector and the WebRTC event handler.

### Diagnostic conclusion

The incoming KICKED branch is not simply a text label: it is gated by state comparisons and then creates callback/task work. The available evidence still cannot distinguish whether the user's persistent screen is caused by a stale local state, a room-level server kick, or another server-side restriction. A safe repair target would only be a stale local presentation state after a fresh server-accepted join; changing the event gate or ignoring a fresh denial would bypass the room's authorization decision and is not an acceptable fix.

No IPA bytes were changed. No build, signing, installation, or runtime test has occurred.


## Same-room re-entry clarification (2026-12-20)

The reported symptom is now narrowed: the user is removed by the host and cannot re-enter that same room. This is materially different from an account-wide or device-wide ban.

### Evidence-based classification

- The executable has a dedicated outgoing kick-request marker (KICK_PATH) and a separate leave marker (LEAVE_PATH).
- The WebRTC event handler has an incoming KICKED branch.
- Authentication-ban handling is represented separately by 403/authentication components. Nothing found so far proves that a room kick creates an account-wide ban.
- Re-entry denial for the same room may be enforced by the room service using room membership/ban state. The binary strings do not reveal the server retention period, room-side policy, or whether the host can reverse the decision.
- There is no verified evidence yet of a client-side persistent room-kick flag, nor evidence that changing accounts or clearing local state would legitimately restore access.

### What remains to trace

1. Resolve KICK_PATH and LEAVE_PATH references from metadata to their consuming request-builder code, including final URL construction and request method where recoverable.
2. Trace the userKickedFromRoom: selector to its owning class and call sites.
3. Trace the room-join response path and identify how an explicit same-room denial is surfaced to the UI.
4. Compare the join-denial path with the KICKED event path to determine whether the UI message is server-provided or generated locally.
5. Only consider a client fix if a fresh join is accepted by the server but the client incorrectly retains a previous room state. Do not suppress or rewrite a fresh server denial.

### Current result

This pass does not establish a client-side bug or a safe binary patch point. It narrows the symptom to same-room re-entry and rules out treating it as a proven account/device ban. No IPA modification, signing, or runtime test has been performed.


## Mesh join and kick-state metadata pass (2026-12-20)

A further targeted string-table pass around the mesh/lobby and WebRTC code produced these additional findings:

- The app identifies rooms as meshes in this code path (`Rave/MeshModel`, `Rave/RoomClient.swift`, `Rave/MeshView.swift`).
- The room model's serialized field-name cluster includes `users`, `likeskips`, `kicks`, `voteOriginator`, `clearedVotes`, and `stateSyncVersion`. This proves that a `kicks` field is part of a decoded mesh-related data structure, but does not prove its exact schema, whether it is a ban list, or whether it is consulted during join authorization.
- The app contains the internal notification name `rave-user-kicked-from-room-notification` and a separate log string `got kicked from rave`. These are consistent with a room-kick notification path in addition to the WebRTC `KICKED` event. Their observer/posting call graph is not yet recovered.
- Lobby/room entry diagnostics include `enterMeshViaRouter: getMeshInfo failed for`, `lobbyJoinBug: getMeshInfo 404 not found`, `Cannot get mesh info`, `Cannot parse mesh info`, and `Failed to create url for path=/meshes/`. These show that room entry has a mesh-info lookup stage and can fail before WebRTC room transport setup. They do not prove that a kick specifically causes the 404.
- WebRTC setup has its own `failed to join. error:` and `Failed to join room` diagnostics, followed by transport creation and socket setup messages. Thus, mesh-info retrieval and WebRTC transport/join are distinguishable stages in the client flow.
- The reconnect code also reports `Gatekeeper returned an error when getting a new mesh model during reconnection` and `Failed to find rave during reconnection`, showing that reconnect may re-fetch room/mesh metadata rather than simply reuse an existing socket.

### Updated flow model (evidence-based, not all call edges proven)

1. Lobby/router entry requests mesh metadata (`getMeshInfo` / `/meshes/` path construction).
2. The app parses a `MeshModel`-related response; the model's key set includes a `kicks` field.
3. A later room-client/WebRTC phase establishes the room socket and transports.
4. A room kick can be surfaced through the `rave-user-kicked-from-room-notification` marker and/or the WebRTC `KICKED` event. The exact relationship between these mechanisms remains unproven.
5. On reconnect, the app can fetch the mesh model again; this is a separate step from reconnecting the room socket.

### Important unknowns

- Whether `MeshModel.kicks` represents kicked user IDs, kick events, counters, or another structure.
- Whether the `kicks` field is returned by the server for all users or only room owners/admins.
- Whether `getMeshInfo` returns a denial, a 404, or a successful model when a previously kicked user tries to re-enter.
- Whether the notification is posted by the WebRTC event handler, a model update, or another service.
- The exact URL, method, response schema, and error mapping for the room join request.

### Current conclusion

The strongest new lead is the `MeshModel` serialized `kicks` field alongside the explicit mesh-info lookup stage. This is a better next target than account/device authentication. However, static strings alone cannot establish that this field is the host's kick list or justify altering it. No server authorization response has been bypassed, no client state has been changed, and the IPA remains unmodified.


## KICKED handler disassembly refinement (2026-12-20)

A direct disassembly pass around the WebRTC event handler and notification-name initializer confirms:

- The KICKED branch compares the event name against the literal kicked before entering its dedicated continuation.
- The branch then reads an object reference at offset +0xC0 from the current event/state object. If that reference is null, it takes a separate asynchronous continuation; if non-null, it allocates and launches a Swift task using that object. This establishes two distinct handling paths, but the object type and task's semantic effect are not resolved.
- The literal rave-user-kicked-from-room-notification is initialized into a static Foundation string global by a small initializer at VA 0x100C7332C–0x100C73328. This initializer only creates/stores the notification name; it does not post the notification. The posting site and observers remain unresolved.
- The disassembly does not support patching the KICKED branch or notification initializer as a legitimate fix. The server-originated event must remain authoritative.

No IPA bytes were changed. No build, signing, installation, or runtime test has occurred.


## MeshModel.kicks exact field type recovered (2026-12-20)

A targeted parse of the Swift field-descriptor metadata resolves the previously unknown type of the `kicks` property:

- The `Rave.MeshModel` field descriptor has eight fields: `metadata`, `meshState`, `users`, `votes`, `likeskips`, `kicks`, `voteOriginator`, and `clearedVotes`.
- The field record for `kicks` points to the Swift mangled type `SaySiG`; `swift-demangle` resolves this exactly to `[Swift.Int]` (an array of integers).
- A second field descriptor repeats the same eight field names and field ordering, consistent with a related descriptor/accessor representation.
- This is stronger than the earlier string-only observation: `kicks` is a typed integer array in the MeshModel data model. It is plausible that the integers identify users or kick records, but the metadata alone does not identify their meaning, whether the current user's ID is checked, or whether the server uses the field to reject re-entry.

### Practical implication

The next legitimate diagnostic target is the code that decodes/updates `MeshModel.kicks` and the server's mesh-info/join response. A safe client correction would require evidence that the server accepts the join but the local app mishandles the accepted model. The field type by itself does not justify clearing, filtering, or falsifying kick entries.

No IPA bytes were changed. No build, signing, installation, or runtime test has occurred.


## Mesh-info 404 control-flow trace (2026-12-20)

A code-reference scan and ARM64 disassembly now resolve the previously observed lobby 404 diagnostic to executable control flow:

- The string `lobbyJoinBug: getMeshInfo 404 not found` is referenced from code at VA `0x1001B8B68` (ADRP/ADD pair). The nearby path loads an HTTP status value and compares it with `0x194` (404) at `0x1001B8B20`.
- When the status is exactly 404, execution takes a dedicated branch that constructs/logs the 404-specific message, then reaches a common async return path around `0x1001B8F40`. Non-404 statuses take a separate path. This confirms that the app explicitly distinguishes a mesh-info 404 response rather than treating it as a generic WebRTC socket failure.
- `Cannot get mesh info` has a separate nearby reference at `0x1001B8C58`, in the same broader async continuation. The function also has distinct branches for a missing/invalid response object and later model-processing work. The full semantic meaning of its returned boolean values is not proven, so they are not labeled as “kick denied” or “join denied.”
- The URL-construction diagnostic `Failed to create url for path=/meshes/` is referenced at `0x10019C478`. That code constructs the diagnostic string in a separate async continuation, supporting the existence of a URL/request-construction stage before the mesh-info response handling.

### Diagnostic significance

The binary now supports a more precise test distinction: a same-room re-entry failure that reaches the mesh-info 404 branch is failing before the WebRTC transport join stage. A failure that instead reaches WebRTC `KICKED` or transport/socket diagnostics is a later-stage failure. The binary alone still cannot tell whether the server intentionally returns 404 for a kicked user, whether the room was deleted/unavailable, or whether a stale room identifier is involved.

No IPA bytes were changed. No build, signing, installation, or runtime test has occurred.


## Native Invite-button re-entry path (2026-12-20)

The user clarified that the host restores access by sending an invitation through Rave's in-app Invite button, not by sending an external room URL. A fresh string/metadata scan of the supplied executable found:

- Rave/InviteFriends.swift, Rave/QuickInvite.swift, InviteFriendsViewModel, inviteFriends_send_invitations, and INVITES_PATH.
- The invite UI and room-entry state contain invitedMesh, isInvitedMesh, pendingEnterMesh, invitedFriendsQueue, and quickCreateInvitedUsers.
- The app has separate join_mesh_private and join_mesh_public markers.
- The app includes restrictInvites UI/settings strings and invite-only room analytics, showing invitation handling is a first-class room access flow rather than merely a share-link display.
- Kick-related UI metadata includes KickedAfterBlock, KickedMessage, and kickedChatMessage; these strings do not by themselves establish the server's authorization rule.

### Updated diagnostic interpretation

The fact that an in-app invitation restores entry is consistent with the app having a distinct invitation-authorized join route or invite state that is not equivalent to ordinary lobby discovery/re-entry. It does not prove the invite bypasses a kick restriction: the server may explicitly allow an invited user, the invite may refresh room membership state, or the host may be undoing/replacing the prior restriction as part of the invite workflow. The exact behavior must be established from the request/response flow.

### Next safe trace

Trace INVITES_PATH, invitedMesh / isInvitedMesh, and pendingEnterMesh into the room-entry router, then compare the request path and server response for an ordinary re-entry versus an in-app invitation. Preserve server-side authorization: do not force the invited state locally, forge invite metadata, or suppress a fresh KICKED/denial response.

No IPA bytes were modified, built, signed, installed, or runtime-tested in this pass.


## Invite flow metadata cross-check (2026-12-20)

A fresh extraction of the exact executable string table confirms additional invite-specific implementation markers:

- `invitefriends_send_invitations` and `INVITES_PATH` identify a dedicated send-invitations API path.
- `invited_users:` and `invitationAccept` appear in the binary, consistent with invite payload/acceptance handling. Their exact enclosing request/response structures are not yet proven.
- `Invitation summary:`, `No invitations to send`, and `invitations in batches of` show that invitation sending has its own batching/summary logic.
- `invitedMesh` is one of the lobby mesh categories; `isInvitedMesh` is a property in the lobby card/view metadata. These are not proof of a server authorization override.
- `DeleteInvite` and `onInviteDeleted` show that an invitation can be removed through a separate UI/model action.
- Room privacy metadata includes `InviteOnly` and `restrictInvites`, so invitation visibility/eligibility is governed by additional room/account settings.

### Updated conclusion

The in-app Invite button is backed by a distinct invitation subsystem (send-invitations path, invite-related state, acceptance marker, and invite deletion). This strengthens the hypothesis that an invitation can cause a different membership/discovery state than ordinary re-entry. It still does not prove that the invite overrides a kick: only a server-accepted invitation/join response can establish that. The next reverse-engineering target is the caller/consumer of `INVITES_PATH` and the `invitationAccept` path, then compare them with the mesh-info lookup and join response.

No local kick list, invitation state, or authorization response was modified. No IPA was built, signed, installed, or runtime-tested.


## Invite-string provenance correction (2026-12-20)

A contextual re-check of the extracted string table found that the earlier interpretation of `invitationAccept` as an app room-invitation acceptance marker was incorrect. The string is adjacent to OMID advertising SDK JavaScript bridge/configuration strings (`com.omid.library`, `mediaPlayerVolume`, `adUserInteraction`, `OM SDK has not been activated`, etc.), so it is ad-measurement metadata and must not be used as evidence for Rave room invite acceptance.

The app-specific invite evidence that remains valid is: `Rave/InviteFriends.swift`, `invitefriends_send_invitations`, `INVITES_PATH`, `invited_users:` in a Rave universal-link/deep-link diagnostic context, `invitedMesh`, and `isInvitedMesh`. `pendingEnterMesh` is a generic pending-state property and is not by itself proof of invitation authorization. The exact invite-acceptance request/response and the relationship to same-room kick enforcement remain unresolved.

This correction supersedes any prior statement in this report that treated `invitationAccept` as proof of an app-level invite-acceptance flow. No IPA bytes were changed.


## In-app invite path contextual string audit (2026-12-20)

Re-inspected the extracted strings in surrounding context rather than treating isolated names as proof:

- `invitefriends_send_invitations` is adjacent to `Rave/InviteFriends.swift` and `Rave.InviteFriends`, confirming this is an app-specific invite-friends action.
- `INVITES_PATH` occurs in the app's API constant-name cluster alongside `KICK_PATH`, `STATE_PATH`, `ENDSTREAM_PATH`, and `LEAVE_PATH`. This establishes a dedicated invite API constant but not its HTTP method, payload, or acceptance semantics.
- The diagnostic `wemesh link: video_url: ..., invited_users:` appears in the universal-link/deep-link string cluster. This is evidence that the Rave link/deep-link handling can carry an `invited_users` value; it is not evidence that the host's Invite button directly creates a particular join token.
- `invitedMesh` appears in the lobby mesh category cluster beside `friendsMesh`, `localMesh`, and `publicMesh`. `isInvitedMesh` appears beside lobby-card callbacks such as `onEnterMesh`, `onInviteDeleted`, and `onRoomUpdated`, indicating an invited-room category/card state.
- `pendingEnterMesh` is a generic property name and must not be treated as invite-specific without a recovered caller.

### Current best-supported flow hypothesis

The host's in-app Invite action likely uses the InviteFriends subsystem and the `INVITES_PATH` API; the recipient's app can represent the room in an `invitedMesh` lobby category, and Rave deep links can carry an `invited_users` field. These are separate observations; the executable analysis has not yet proven the exact edge connecting them or whether the invite modifies server-side kick eligibility. The safe conclusion is that invitation is a separate supported product flow, not that it overrides a kick.

### Next evidence required

Recover code references/callers for the `INVITES_PATH` constant and `isInvitedMesh`/`onInviteDeleted`, then inspect the mesh-entry router's handling of a room selected from the invited category. The server's response remains authoritative; no local invite state should be fabricated and no KICKED/denial event should be ignored.

No IPA bytes were modified, built, signed, installed, or runtime-tested.
