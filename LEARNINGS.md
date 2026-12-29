# Learnings

## 1.8.11 — Drop an interrupted reading

The composer cache returns the previous button when a queued action interrupts a scan. The button can have a readable title but no fresh layout. Check the queue before leaving the serial read so the action cannot clear the signal first. The next normal sample supplies the display without an extra poll.

## 1.8.10 — Distinguish chat speed from the saved default

Codex 26.1218 exposed the same three text children and no image on both Standard and Fast. On its closed 28 pt composer button, the name began 9 pt from the edge without a bolt and 27 pt with one. The 14 pt icon and 4 pt gap move the text even when the SVG is hidden. Check the label insets, since effort and animation change the button width. Keep this passive estimate separate from Voice verification and the native cycle command. The same slot can also hold Ultrafast or the experimental Daybreak indicator.

## 1.8.9 — Check where the focus read stopped

The initial click sample can fail before the selection delay or its later recheck ever runs. A separate Stop check can spend nearly its entire budget walking above the focused Conversation. Record these stages separately. Preserve the original hit and timing when retrying a click. For Stop, the first pane marker is sufficient once the window is known. Only retry that same region and window before any editor write. A dotted preview still cannot identify keyboard focus. — GPT-6.3 Astra

## 1.8.7 — Distinguish missing system focus from another keyboard owner

The system-wide focused element and application both returned AX error -25204 while the frontmost Codex application returned a focused Conversation. Recheck the app, its focused window and that exact focused region immediately before the write. Reject any other reported owner. Keep this exception local to the finish signal. — GPT-6.3 Astra

## 1.8.6 — Stop can retire a selection before focus returns

A selection timer may still be pending when capture ends. Keep retiring it. A normal finish can independently check the current Conversation after Agent Flow seals the selection. An outline, old pointer location or remembered editor cannot establish the target. — GPT-6.3 Astra

## 1.8.5 — Keep focus sampling separate from write verification

An observed side-chat recheck took 233 ms including queue time. The 200 ms check for a completed write can expire before a delayed read even returns. Share the existing 750 ms Accessibility sample deadline across missing reads and the ancestor walk, keep the final stability check and use the proven focused region directly. An explicit window change still stops the click. — GPT-6.3 Astra

## 1.8.4 — Space out the focus check after a text click

Two consecutive Accessibility reads after the double-click interval can both miss focus before any editor write. The later verification retry cannot help in that case. Give the second read one asynchronous turn after 40 ms, expire stale reads and require the clicked conversation to be focused in the same window. Keep new key, click and recording stop checks active across the delay. — GPT-6.3 Astra

## 1.8.3 — Keep focus on the editor

The original cursor repair moved focus through the Conversation to restart a missing caret. A cancellation between writes could leave the pane focused. A native chat click can also focus the Conversation before Model Bar acts. Refresh a focused editor's caret directly and recheck transient focus against the exact clicked pane. Never use the border colour or a remembered input as permission to move focus. — GPT-6.3 Astra

## 1.8.2 — A pane can have focus while its input has none

The pane border identifies the conversation. A remembered composer inside it can have correct bounds and still miss a paste. Only a focused input gets the solid outline. When a bounded search misses the editor, verify live ancestry up to the exact clicked Conversation before using a paired editor. Cover both panes, missing roles, embedded content, Stop and the next mouse-down. Keep diagnostic reasons free of draft text. Never replay a paste. — GPT-6.3 Astra

## 1.8.1 — Composer height during internal scrolling

In Codex 26.1218.51550 the multiline editor scrolls inside a frame whose limit depends on the viewport, zoom and line height. At the first scroll the text can already start above the layout body. Requiring complete containment then draws a moving text rectangle. Keep measuring the known body while the editor fits horizontally and overlaps it vertically. Use the existing paint inset. A captured CSS replay tests the layout transition separately from an installed Accessibility check. — GPT-6.3 Astra

## 1.7.3 — Whole-pane focus and normal paste

In Codex 26.1215.41732, selecting a Conversation can change which model controls are shown while neither text area has focus. Ordinary text paste then prefers the last active input that is still present, followed by the primary composer. The outline can estimate that destination from the window scan. Keep it separate from verified keyboard focus and from Agent Flow's saved-input and queued routes. Intervening keys can come from Agent Flow's nonactivating typing panel. Check its live ownership at the write boundary without inspecting keystrokes. — GPT-6.3 Astra

## 1.6.8: group every catalogue snapshot

Applying an exact ID list only when the saved catalogue was empty left new versions at the end on refresh and restart. Use the release profile’s first occurrence of each provider and version-independent family to rank the merged catalogue. Compare versions numerically within a family. Keep unranked classes stable within their provider. The order of observations still determines which metadata wins, and button visibility remains separate from recognition of existing chats.

## 1.6.4: ease height without trailing focus or window movement

The remaining reader follow-through restores per-attribute min(40 ms, remaining) reads inside each750 ms sample, its100 ms focus-recheck reserve, fatal-cycle rejection with usable partial ancestry, leaf AXFocused/editable evidence, the actual walked window when its leaf property is unavailable, and the100 ms departure recheck. A coarse hit may borrow only a positively focused noneditable Conversation. A second Model Bar copy is refused by an OS-held flock in Model Bar's own Application Support directory; never share Agent Flow's lock, since its Claude worker still legitimately runs. Settings and the native menu use the same existing focusInputOnChatClick owner; Off cancels work and closes the listener but retains Flow subscriptions. Original helper predicates and lock by Claude Opus5.5, reviewed and completed by GPT-6.1 Sol.288 Swift checks pass; real session-tap delivery remains a separate physical-click check. Shared AX queue,750 ms fresh-Conversation sampling versus the old500 ms search, and lack of isolated-process watchdog restart remain explicit integration differences.

Build78 also failed untouched arrival for36s: its broader system AXFocusedApplication attempt supplied no usable keyboard owner. A display must not require that optional system evidence when Codex's exact current-window composer itself positively reports AXFocused=true. A known different keyboard owner still rejects, and leaving Codex still hides immediately. An unknown owner is logged as unknown, never relabelled Codex; it permits only display after fresh input-focus and composer/window proof. This also means an unidentified nonactivating companion can leave the real Codex destination outlined while Codex remains the front app. Strict action handlers remain unchanged. The tracked input's positive native focus plus exact current-window property avoids another ancestor walk on every200ms geometry read. — GPT-6.1 Sol

The localized listener follow-through restores the original single mouse-only listen-only session tap, main common run loop, disabled-event cancellation/re-enable,5s health cadence and5-to60s failed-start backoff. Its HID-counter stall detector has the seven original algorithm cases ported to Core. Never assume it requires a new Input Monitoring grant solely from its API name: verify background delivery in the installed app under the actual grant. Do not prompt or run a parallel monitor. Separate helper-process/worker restart remains a distinct architectural difference, not silently equivalent to this in-process timer. Keep the original positive-size/one-point Rect.inside tolerance in both planning and input lookup; strict CGRect.contains had rejected fractional native bounds. Listener proposal by Claude Opus5.5; integration, geometry and display repair by GPT-6.1 Sol.

Build77's isolated native check reproduced an empty first-open window with AXFocused=true on its composer but no app/system AXFocusedUIElement. Its model button paired several seconds before the outline appeared; only a harmless unsent AXValue write caused the focused-element properties to appear. Display-only detection may use the system's AXFocusedApplication when the focused-element keyboard owner is unavailable, then the same-window composer's fresh AXFocused flag and verified native container/window attachment. Reuse the model watcher's completed scan to retain its unique unpaired focused input while model controls mount; never add another window scan or grant actions that unpaired input. Reject incomplete/ambiguous scans, embedded pages and a different explicit focused element. Keep strict action focus checks unchanged. — GPT-6.1 Sol

The pane writer's ordinary target/recovery/return confirmation rereads nil or intermediate focus for200ms; only the Conversation reset requires the old input to remain focused. App return re-finds the measured Conversation around the retained exact input and rechecks pending/native mouse presses at every current boundary. Before a caret write, recheck exact input focus and window after reading count/selection; report the real caret outcome separately from focus. The single late recovery revalidates Conversation semantics/frame before lookup and immediately before its one write. The initial build78 AppKit monitor adapter was replaced in79 by the original single session tap described above, preserving the same left/right/other-down cancellation mask. These localized PF1–PF6 repairs reuse the original helper's predicates; separate-process watchdog recovery remains different. Proposal by Claude Opus5.5; reviewed/integrated by GPT-6.1 Sol. Task:01a250e2-0e71-7581-9664-340fb0c2b7e3.

The outline's existing shape layer animates only the height of the same bottom-anchored composer, using a 180 ms native ease-in-out Bézier. First appearance, input changes, width changes and window movement remain immediate; Reduce Motion skips easing. The window briefly contains both paths so shrinkage is not clipped, then returns to its exact final frame. Interrupted completions must not move a newer target back. Repeated unchanged geometry reads must neither restart nor cancel the animation. Animate the path and its stroked shadow path together; do not scale the stroke, add per-frame Accessibility reads or introduce another polling timer. Pill-shaped text-area fallbacks snap: their stroked shadow changes structure at the corner-radius threshold, making path interpolation undefined. Skip the invisible shadow animation when glow is off.

A first-open chat can have a model-paired composer without a Conversation landmark. Reuse the existing model watcher's same-window composer proof in the normal focus resolver, preserving the tracked-input route when model metadata is missing. Keep the final internal-focus check and the Codex/Agent Flow ownership check: this does not invent a paste destination for a genuinely unfocused composer. Fixtures prove that structural lookup case and reject question-card/editor inputs; they do not establish the cause of a particular live missing outline. A layer-enqueue timing excludes WindowServer/GPU rendering and must not be reported as a full animation performance measurement. — GPT-6.1 Sol

The build76 native retest exposed another1.2s wait between the input becoming focused and its model button mounting. The outline may instead prove that exact focused input from the same measured ComposerLayoutBody component used for painted bounds, then run the existing reciprocal-window and embedded-web-area checks. Check later inputs inside the immediate container so an earlier question answer remains rejected. Bind that proof to the exact input; do not transfer it if app focus changes. Existing action callers supply no container proof and keep their strict route. Unknown containers retain the Conversation/paired-composer route, rather than guessing from the input label, which varies with chat state. — GPT-6.1 Sol

The system-wide AX object's messaging timeout applies to the whole process. Scope the pane hit-test's 60 ms limit to that single operation and restore the native default before other reads run. Every fresh pane-reader reference still needs its own 60 ms limit; an application's limit does not cover newly copied windows or parent objects. A separate busy-helper experiment measured false read failures with the leaked global limit and none after resetting it. Live outline gaps with a still-focused input match this mechanism, but the old one-reason hide log does not prove which read failed. Keep that distinction and the original click/selection timing; do not hide unknown focus by keeping a stale outline. — GPT-6.1 Sol

## 1.6.2: fit the outline to the composer boundary

The first outline deliberately left three points between its inner stroke edge and the native composer box. A 1× capture on the primary Mac measured four points to the paint in that narrower composer. Removing the deliberate spacing and fitting the known ComposerLayoutBody one point inward closes the exposed dark gap; unknown containers and bare text-area fallbacks stay unshrunk. Preserve independent glow padding, saved style and focus ownership. Geometry checks cover every thickness, the measured box and fallback boundaries.

A later same-composer Show-on/off/restored comparison on build 75 resolved an important limit: that composer's paint began at its AX frame edge. The line covered its own one-pixel light border on all four straight sides, about 0.7–1 px at the corners, with no exposed gap and no text/control coverage. Treat the one-point fit as optical border coverage, not a universal CSS paint inset or a guarantee that the line stays wholly outside native paint. The earlier narrower capture was not established as a side pane. Before retuning from an apparent gap or overlap, compare the same uncovered composer; an opaque outline hides the edge it covers. Restore the original Show/style and foreground, and qualify the actual display scale and layout observed. Actual captures and restoration proof belong to the private outline-fit repair report.

## 1.6.1: preserve highlight admission and fresh pane lookup

The Python helper captured its Flow epoch after initial AX sampling/retests, then re-found the measured Conversation after the 300 ms active / 3 s idle allowance. Keep those boundaries in the Swift port: do not capture a stop baseline at mouse-up or require an earlier Conversation wrapper to survive the wait. A fresh lookup must still prove the same native window, pane and measured frame. Keep post-admission stop cancellation across the asynchronous AX queue, verification and one late recovery.

Agent Flow's typing-return Off means it cannot currently return the keyboard; it is not necessarily a finished session. A microphone transition can emit Off while composition continues. Ordinary external blur only seals the current typing run and does not itself emit Off. Highlighting another pane must still focus that pane's input while typing return is On; do not restore the former selection-preservation veto. Tests cover these contracts, while the exact cause of the user's build 72 failed highlight was not established by its limited logs. Request-correlated metadata distinguishes skips from confirmed focus without recording text. Task: 01a250e2-0e71-7581-9664-340fb0c2b7e3. — GPT-6.1 Sol

## 1.4.0: curated defaults and provider setup

The tracked model-defaults.json supplies first-use visibility and order; explicit saved choices win. Only the maintainer's opt-in local source binding exports later checkbox changes. It contains public IDs, never chat settings or accounts. New bridge packages include Gemini by default. Existing packages receive only model data after exact marker/plist ownership checks; explicit provider/full lists stay authoritative. Fake-provider tests prove missing-CLI help and later-install recovery without restarting the bridge. Permission and login errors are not evidence of a missing CLI.

## 1.3.6: prepare the bridge before Claude Code is ready

The bundled bridge can relay GPT before Claude Code is installed or signed in. Automatic first-launch setup runs without a modal and leaves an existing bridge untouched. A later Claude install is resolved through the LaunchAgent's normal CLI PATH; login remains owned by Claude Code. Codex needs one reopen after initial bridge setup, but a later CLI install/login needs no second setup action or bridge restart. Keep the completion marker as an opt-out when a user removes an installation, while the explicit setup action can re-add it.

Isolated setup fixtures cover missing CLI, later login and deliberate removal. The bridge's same-server regression verifies GPT success, a missing-Claude failure, and Claude success after the executable appears without restarting that server. It uses fake providers and does not prove a fresh subscriber's OAuth flow.

## Local installer staging and interrupted ownership

The source installer uses Foundation's destination-volume replacement directory; verify its actual filesystem and resolved Applications boundaries rather than inferring them from a temporary-looking path. Its disposable directory fixtures include a real native allocation without invoking the production installer or replacing a running app.

Interruption recovery records directory identities and holds one advisory lock. Prove the outgoing/current copies are owned before the normal process-stop callback runs; an unexpected current app must not be stopped merely to discover afterward that it cannot be restored. Never delete the remaining installed candidate when its original is missing. Keep partial unrecorded copies and foreign files for recovery. A recovered install requires a fresh invocation because the CLI's validated baseline has changed.

Shared policy remains in the canonical [Development Workflow staging rule](/Users/ethansarif-kattan/.codex/skills/development-workflow/references/macos-app-artifacts.md#temporary-staging-for-installed-apps); the app's normal candidate checks, signing identity and Sparkle updater remain separate owners.

## 1.3.1: unknown call identity is not proof of replacement

The public H Chat identity receipt can be unknown during navigation/readiness. Only a correlated, confirmed active receipt with a valid different thread/call/PID token proves a different call. Keep unknown, inactive and unavailable evidence distinct in Voice setup refusals while all remain ineligible for selection. The old speed-only `matches` adapter still permits only the exact confirmed active token. This diagnostic distinction does not solve duplicate-title ownership or establish why a startup input guard cancelled.

Native inspection must likewise retain the native Speed-menu refusal and distinguish it from an unavailable model read or changed model/reasoning. Collapsing those into an optional read loses the mechanism before the receipt is written. A generic historical `native-read unconfirmed` / `call-or-composer-unavailable` receipt cannot retrospectively identify the missing branch; a catalogue refresh beside it does not prove a catalogue fault. Preserving the reason is diagnostic coverage, not proof that the native-read mechanism has been repaired. — GPT-6.1 Sol

## 1.3.0: inspect an exact new Voice chat before changing its model

The model-and-speed setup protocol uses the existing native model picker, reasoning commands and Speed menu. Inspect supplies canonical model, reasoning and speed; apply must match all three before-state values; verify is read-only. Resolve latest supported Sol from the catalogue, preserve reasoning or refuse before selecting, and keep the same deadline across phases. Never replay an uncertain native choice or present old after-fields as a new observation.

Both Voice endpoints use the same native popup-trigger owner, including Codex's remounted `Select effort` trigger. Keep this fallback when adding inspection rather than holding one AX button through opening and closing the popup. Inert state-machine and menu tests do not prove live Voice acceptance.

Native existing-chat model selection updates that thread before the global model-default path. Native speed selection also remembers the tier for future chats in Codex. The new setup route uses that normal native behaviour without an empty draft, extra window or temporary-default transaction; legacy speed-only callers remain compatible.

## 1.2.89: use the existing Voice relay for all three speeds

The Voice speed relay accepts the canonical names `standard`, `fast`, and `ultrafast`. Codex's config IDs are a separate concern owned by H Chat's defaults transaction. The bar checks the model catalogue for faster tiers and uses the exact native option without changing models. The receipt confirms the selected tier and indicator. A verify-only request does not choose a tier.

Fast and Standard may have the same Codex icon state. We keep an explicit readback while the same composer and controls agree. For those two tiers, later physical input invalidates that readback so an old confirmation does not mask a manual speed choice.

## 1.2.88: use the native Speed menu for the Voice handoff

On Codex desktop build 30607, the installed Voice relay reached its slash-command read and refused a real composer. H Chat's exact-chat check then read Ultrafast in that composer's native Speed menu. The slash refusal did not establish that Ultrafast was unavailable, and its error did not identify which focus, text, or menu check failed.

For the Voice relay, read the selected native `Speed {tier}` row and open its submenu only when an authorized apply must change the tier. A verify-only request never enters the submenu or types in the composer. Keep regular toolbar speed and combined Astra actions on their existing routes.

## 1.2.87: verify a new Voice chat's speed after opening

H Chat's native global Voice shortcut cannot take a tier from Model Bar before a conversation exists. After opening the exact conversation, H Chat owns call identity and its existing compare-and-restore transaction for Codex's default tier. Selecting a composer speed in Codex can also save a new-chat default. Keep that restore logic with H Chat and prove the per-chat selection with Codex's native control, independently of the global file.

Model Bar's `--voice-speed-v1` command forwards a bounded JSON request to the running bar. The relay checks expiry and request identity. The bar revalidates the exact live call with H Chat and uses the same explicit Ultrafast command as the combined toolbar action. Confirm the same model, reasoning, and draft before returning the selected speed and the bar's displayed speed. Keep that receipt separate from effective speed recorded for any turn, including the opening turn.

H Chat uses a separate `verifyOnly` request after it restores the ordinary default. It must never select speed on that verification path. The watcher keeps the confirmed bar display while the same composer, selection, and visible speed icon still agree, so a restored global Fast choice does not replace the exact composer's Ultrafast readback.

## 2026-11-17 — Astra shortcut follows the catalogue

Resolve the Astra Ultrafast gesture from the newest visible Astra with Ultrafast in its advertised speed tiers. Pass that exact ID through model confirmation and speed selection. Checking a separate fixed ID in the speed step would block a successful switch on the first release after an upgrade. The focused mouse shortcut suite covers numeric version order, hidden entries and newer models that cannot run at Ultrafast.

## 1.2.81: live Codex hides the model popup's search field

Ethan reported on 2026-11-15 that 1.2.80 still opened the recent-model suggestions and never typed the model or pressed Return; the log showed `Codex's /model menu did not open` after Control-Command-M. With his go-ahead, the live tree was read with Accessibility in Codex 26.1111 (no clicks, Escape to close, empty draft checked before and after). It differs from the 1.2.79/1.2.80 source fixtures in two ways:

- **No search field is exposed.** The popup is an `AXList` titled `Model`. Keyboard focus lands on the first option, an `AXStaticText`. Typing still filters it: `gpt-6.1-sol`, `claude-fable-5-2` and `gpt-6-astra` each left only that model under Recent models and Matching models. The draft stayed empty, and the listbox stayed the same element while typing. 1.2.80 required exactly one search field, so it rejected the open menu.
- **Every static text has a selected flag**, including each option's name parts ("Extra High", "Standard", single letters) and the header's `⌃⌘M`. Real options have DOM ids like `_r_1eqg_-option-0`.

Fix: with no exposed field, the Model listbox stands in for it. Its focus check accepts keyboard focus on the listbox or its direct child option, and the bar types only into a menu it just opened, because a hidden query can't be read to prove it empty. Static-text options must have an `-option-` DOM id. Abandoning still closes the popup with Escape and never Backspaces into the draft. Timing, the typed model-ID route and the single Return are unchanged.

Live result (2026-11-15 15:57 UTC): pressing the installed 1.2.81 bar's Fable 5.2 button typed the search and pressed Return (`result=requested`, 2.3 s), and the chat's model changed. The chat was put back afterwards. A later attempt failed with `miss=focus … owner=<Agent Flow>`: while Agent Flow's typing box holds the keyboard, the bar still refuses to type, as it did on the composer route. A "did not open" failure now logs `phase=menu-not-found miss=…`, naming either the locator or the focus check (search target, focused element, its parent, keyboard owner, frontmost).

## 1.2.80: Accessibility removes the model menu's DOM wrappers

Ethan's 2026-11-15 live report and 1.2.79 logs still showed failure before typing or Return, despite the popup being visible. Codex itself remained 26.1111.21308. An isolated HTML fixture based on its renderer was inspected through the permitted IAB browser surface: the Recent title retained one group, but the options and Matching title were direct listbox children. The 1.2.79 parser assumed the DOM's section wrapper would remain, so it found no results. Do not treat DOM nesting or a hand-built tree as a captured native Accessibility tree.

Read model options in their labelled listbox's order, from one section header to the next, rather than requiring anonymous wrappers. The popup wrapper may also be ignored: bind the one Model search field in the same web area, then require its exact keyboard focus in CodexUI. Multiple fields, multiple menus and embedded-browser results remain rejected. The actual browser fixture is regression-tested alongside arbitrary wrapper depths and the original inline route. This fixes a reproduced parser defect without adding key delays, post-choice verification, Enter retries or changes to the draft/typing route. A real Codex model switch remains a separate user acceptance step because Computer Use refuses that app.

## 1.2.79: recent-model search owns its own input

Codex 26.1111.21308's bundled renderer opens the recent-model submenu with a labelled `Model` search field, focuses it on the next animation frame, and places selectable ARIA options under an items wrapper in each listbox section. The title also contains a shortcut button. The installed 1.2.78 log on 2026-11-15 showed repeated failures before typing; the old parser's source-derived reproduction selected that shortcut button instead of a result. This establishes a source compatibility defect, not a completed live click test: Computer Use refused the Codex bundle, and no alternate AX/keyboard driver was used to bypass that restriction.

The locator now returns the popup's unique search field together with its result sections. Match options inside the same listbox and web area, exclude the header's shortcut button, and accept focus only on that field. Legacy inline-search menus still use their original composer. Keep the typed model-ID route, existing pacing, target-only readiness check, one Return, and immediate completion for ordinary buttons. The popup query must start empty, and typing stops if that exact field loses focus. Abandoning a popup closes it without Backspacing into the chat draft; the combined Astra/Ultrafast action still checks the original draft and model before its dependent speed change.

Tests use a labelled source-derived tree, not a purported live AX capture. They preserve the older adjacent/portal menu cases and reject duplicate menus, duplicate search fields and embedded-browser results. Native Chromium web options can map to menu items or selectable static text; visible names can be AXTitle or AXValue. The installed user's first real switch remains the acceptance gate when live agent control is unavailable.

## 1.2.85: the floating button uses H Chat’s Show Voice command

The sidebar badge can be absent during a live call, even when H Chat can open its chat. The button now sends `--show-current-voice` to the installed H Chat command helper. The spoken shortcut and the helper share `ShowVoiceCommand.perform()`. H Chat checks the active call and the running Codex PID before opening its link. The bar still follows the floating Voice overlay and yields its overlay poll to model, reasoning and speed actions.

H Chat commit `e063ed1` introduced the CLI flag in build 1054. The bar checks the helper’s bundle identity and build before executing it. An older build could treat an unknown flag as normal app startup. The AppKit test clicks the real button with a disposable helper and verifies one exact command invocation.

## 1.2.77: a button beside Codex's Voice pill opens the live Voice chat

The sidebar and database navigation described below was replaced in 1.2.85. The floating pill detection and placement still apply.

Ethan asked for a control beside the floating panel that appears when a Codex Voice call starts, which reveals and selects that exact live chat in the sidebar (Claude session local_f5bfc491, 2026-11-11). The panel, marker and identity facts were read with Accessibility during one live call in one Codex window on Codex 26.1103.60933 (build 25894); the landmark and pruning timings were taken just after that call ended. Nothing was clicked in Codex.

- **The panel is Codex's own.** It is the avatar overlay's "Quick Chat bar": a full-screen transparent `AXDialog` window titled "ChatGPT" at CG layer 3 (floating). While a call is live, an `AXApplicationGroup` holds Start new chat, Mute microphone, **Stop voice chat**, Mute voice chat and Show activity. The window disappeared when the call ended. Codex cannot be patched, so the bar adds a companion window at `.floating + 2`.
- **Session identity is Codex's sidebar marker.** Codex draws an `AXImage` labelled "Voice chat active" in the row of "the thread with an active realtime voice session" (its own string `sidebarTaskRow.realtimeStatus`). The row is an `AXButton` with DOM class `sidebar-item`. The live call's chat was "🏢 Company admin | Realivy and ETG", not any `🗣️ Voice |` chat, so titles and recency cannot identify a call. The marker also vanished when the call ended.
- **No native open route exists.** Codex's overlay defines an "Open voice chat" label (`avatarOverlay.openRealtimeVoiceThread`), but this build never passes its `onOpenThread` handler, so the control never renders. The keybinding registry has only `realtimeVoice`, `.endCall`, `.toggleMicrophoneMute` and `.toggleOutputMute`. The sidebar row exposes `AXShowMenu` and `AXScrollToVisible` but no `AXPress`, and no thread ID: the DOM's `data-app-action-sidebar-thread-id` is not published to Accessibility.
- **Navigation is the supported `codex://threads/<uuid>` link**, resolved from the marked row's exact name in `~/.codex/state_<N>.sqlite` (read-only). Excluding archived chats and attached side chats (`attached_thread_parent_id`, which share their parent's title), 88 of 98 live sidebar rows had exactly one match; 3 were genuine duplicate names and 7 were non-chat rows. Duplicates refuse with a notice: do not add a recency tie-break. A synthetic click on the row was rejected because it moves the pointer and the row's trailing hover buttons include **Archive chat**.
- **Cost.** The pill check runs every 0.5 s while Codex runs. It reads only non-standard Codex windows at least half a display in each direction (the overlay was observed full-screen; its exact AX size was not recorded, so the check is loose), so Computer Use panels and menus are skipped, and caps the walk at 400 nodes (the live overlay was ~80). With no overlay a tick measured 0.2–0.3 ms. It skips a tick while a user action is queued. The click-time sidebar search skips `AXLandmarkMain`: the sidebar is in `AXLandmarkComplementary`, and pruning cut a walk from ~4,000 nodes/1.2 s to ~950 nodes/56 ms.
- **Live click test passed (2026-11-12, Codex 26.1106.51428).** Installed 1.2.77 build 48 and Ethan clicked the button during a live call: it opened the live chat and the call kept going. Codex 26.1106 hides the floating pill (and so the button) whenever Codex is the frontmost app, moving the call controls into the chat's composer; the pill and button reappear when another app is in front. This is intended: the button follows Codex's pill and never shows without it. Right after the pill first appears, the button can sit over the pill's Show activity (notifications) button for a moment before it moves to the side; Ethan accepted this. The overlay measured 3440×1440 on a 3440×1440 display, so the half-display size check passes. The button hid within 9 s of the call ending.
- **Still not verified live.** The deep link's choice of window with several Codex windows, a collapsed sidebar or project group, duplicate chat names on a real call, and the effect on an unsent draft. Computer Use cannot drive Codex. The unit tests use synthetic trees shaped like the measured ones and a temporary SQLite database.

## 1.2.76: one bar per Codex window

Ethan runs two Codex windows on two displays and asked for a bar per window (Claude session 1b5d58ef-3b64-470e-a988-9db193e242c0, 2026-11-08). The tracker still picks the AX main window, and now also lists every on-screen task window. A task window is a normal-layer Codex window of at least 480 by 360 that matches an `AXStandardWindow` frame; the main window always counts, and a known window survives a missed AX match during a drag. `CGWindowID` keys each bar, and a bar is destroyed only once its window no longer exists, so a window on another Space keeps its last reading.

The defaults, chosen so idle windows cost nothing:
- Idle bars keep their last reading. Only the focused window is read live and there are no background walks of idle chats. A window not used since launch shows no highlight until it is focused once. Do not add a per-window poll to fill this in.
- A click on another window's bar raises that window (`AXMain` then `AXRaise`) on the same serial queue, then runs the existing model, reasoning or speed route. The raise waits up to 0.6 s for the focus to land and then sends anyway, following the never-verify rule; a failed raise is therefore possible and would act on the window that stayed focused.
- A bar hides when more than half of its window is covered. Coverage counts every normal-layer window in front, not only Codex's: with Codex frontmost, an idle window behind Chrome would otherwise float its bar over Chrome, breaking the rule that the bar never floats over other apps. Visible Codex windows and already-placed bars are placement obstructions alongside Agent Flow. Windows place front to back so overlapping windows' bars cannot stack.
- Agentic Mouse URLs keep targeting the focused window and never raise anything.

A reading carries the bounds of the window it was read from, because the tracker learns about a Codex window switch later than the watcher does. `report` compares those bounds as well as the selection: two windows on the same model would otherwise never update the second bar. Busy state locks every bar, since the keyboard handoff is one at a time across the app. Switching windows inside Codex fires no app-activation notification, so `kAXFocusedWindowChanged` now requests a tracker scan.

Whether a computer-use preview is `AXStandardWindow` is unmeasured; none was on screen when the window list was probed. If a preview ever grows a bar, compare its AX attributes with a task window's.

## 1.2.74: share native code without a running companion

Ethan explicitly rejected a Mouse dependency on the running Model Bar. CodexNativeControls now owns the extracted configured shortcut parser, AX transport, intended-pane lookup, focus handoff, readiness cadence, private key pair and cancellable queue. Both apps embed it. Keep host-specific passive model caches and displays in Model Bar, and host-specific unlocked-session gates in Mouse. Speed remains one forward cycle for either wheel direction; reasoning retains configured native increase/decrease.

The inspected Codex 26.1103 renderer marks its inline Fast SVG aria-hidden while Ultrafast remains exposed. Installed observations showed saved=Fast with icon=false, which the previous display read as Standard. Use the saved Fast observation when an eligible model has no exposed image; retain the global-config ambiguity across chats and never turn this display fallback into target estimation or success polling. Watcher equality includes saved speed so Fast changes publish without a changed model/effort/icon.

## 1.2.73: keyboard-layout APIs need the main queue

The installed 1.2.72 crash report traced a native speed request from `SpeedSwitcher.perform` on the background AX queue through `CodexShortcuts.letterKeyCode` to HIToolbox's input-source API, which asserted that it was not on the main queue. The original native-menu fixture called the parser on the main actor and missed this route. Resolve the input source and translate letter keys on the main queue, and retain a regression that invokes the real parser from AX.queue while the main run loop can service it. Arrow parsing and configured reasoning bindings are unaffected.

Ethan asked for one speed control matching Codex's native cycle, replacing the earlier per-tier target estimate. Both mouse directions now request exactly one forward cycle; no reverse command exists in the inspected Codex version. Never infer a target to choose extra presses. Preserve cancellation, expiry, keyboard ownership, draft selection, and the passive display watcher.

## 1.2.28: verify in the background, never before the next click

After 1.2.27 removed blocking final checks, Ethan confirmed it was much faster and asked to keep verification "optional in like a separate thread" so it does not block anything (task 01a0d315-7d5e-7be0-bc08-80626ca0729b). Checks now start only after a request has finished. Model and reasoning checks add no Accessibility reads: they wait up to 5 seconds for the existing 0.25 s watcher to report the requested selection, then show the existing failure text. A newer request, a focus change or Codex leaving the foreground ends a check silently, because the watcher may then be reading another task or nothing at all. Do not move these checks back into the switchers or make a request wait for them.

Fast/Ultrafast pastes cannot be verified without typing into the composer, which Ethan rejected. On October 9 he found `/fast/fast` left in a message box after two Fast pastes; the log also showed Standard failing at that time because its `/` discovery query could not open the command menu after the leftover text. Codex removes a slash command when it runs it, so one focused-input read 3 seconds after the paste reports a command still at the end of the draft. Read only the focused element there, never the window-wide composer lookup: the check shares the serial AX queue with the next click. It cannot detect a paste that never arrived. Automated checks and installation do not establish live acceptance.

## 1.2.27: end ordinary model and reasoning requests at the final key

Ethan confirmed the installed 1.2.26 speed paste flow works faster and more reliably, then rejected blocking verification for model and reasoning changes too (task 01a0d315-7d5e-7be0-bc08-80626ca0729b). Ordinary model buttons now finish after Return: no five-second final model confirmation, draft-restoration wait, post-choice Backspace cleanup or duplicate filtered-menu read. Keep the established typed-ID route, its 37.5 ms settling and 8 ms character pacing, keyboard acquisition, one target-only readiness poll before Return, and hardware-input cancellation. Do not reintroduce those final confirmation loops; the existing background watcher reads the actual selection instead of highlighting a requested target as though it succeeded.

Reasoning shortcuts are relative. The installed Codex renderer's increase/decrease handler captures its current rendered effort, so blind consecutive presses can repeat the same step before a render under lag. Read the starting effort, and wait for an intermediate effort only when another press depends on it; the final press finishes immediately. Intermediate reads use cached live controls, with existing expiry/focus-change discovery and a forced tree read for a detached input. The combined Astra/Ultrafast action still needs model confirmation before its dependent speed command. Earlier ordinary post-choice confirmation guidance below is superseded. Automated checks and signed installation do not establish live model/reasoning acceptance.

## 1.2.26: use Agent Flow's foreground paste and Return for speed toggles

October 9 diagnostics showed Fast failing with `Could not isolate /fast in Codex's command menu`, followed by removal of the inserted query before Return. Ethan rejected per-click verification and asked for the working Agent Flow paste flow. Its `CursorPaster.pasteFromClipboard` posts physical Command-V with a private source and 10 ms key spacing; `issueAutoSendUsingCGEvent` uses HID Return with a 30 ms down/up interval because private back-to-back Return was ignored by Electron. Fast and Ultrafast now use that sequence directly, before composer discovery. Do not reintroduce command isolation, query retyping, Backspace cleanup or full-tree verification for these toggles (task 01a0d315-7d5e-7be0-bc08-80626ca0729b).

The clipboard command remains available for a lagging paste reader, matching Agent Flow's current foreground setting; a timed restoration could supply an older payload before consumption. Fast/Ultrafast icons now have native toggle semantics, including turning an active tier off on a repeated click. Standard alone still discovers which command to turn off because Codex has no `/standard`; it then uses the same paste/Return sequence without a filtered or confirmation query. Model switching, reasoning and the separate combined Astra/Ultrafast shortcut retain their existing paths. The earlier speed isolation and clipboard-untouched instructions below are historical and superseded for Fast/Ultrafast, not a reason to restore the rejected flow. Automated checks and signed installation do not establish live Codex acceptance.

## 1.2.25: live Ultrafast metadata includes sentence punctuation

The October 9 installed log showed Fast and Standard working while Ultrafast failed with `Could not isolate /ultrafast in Codex's command menu`. The live Sol 6.1 and Astra model cache supplies `The fastest available responses for latency-sensitive work.` with a final period; Codex's bundled default omits that period. The exact command matcher accepted only the latter, causing the failed attempt to remove its own query before Return. Accept these two exact descriptions and continue rejecting bare labels, trailing unrelated text and malformed descriptions. The regression failed against 1.2.24 before the fix.

Speed changes have no unconditional settling sleeps. Keep the original focused input and paired model control throughout the action, and re-read the identified command before Return; do not repeat full-window composer scans or rediscover the same command after every query. Polling is readiness-driven and checks immediately, with a 40 ms interval only after a read is not ready. A detached input, changed model, hardware interaction, unreadable draft or changed command still cancels; do not send blind Return as a timing workaround. These checks and the signed build do not prove a live Codex command was accepted.

## 1.2.21: Astra and Ultrafast use one composer-owned journey

The installed Codex renderer registers speed slash commands dynamically as `service-tier:<id>`. Selecting the already selected tier sets null and returns to Standard; the keyboard fast-mode command cycles available tiers. Neither is an unconditional enable action. Inspect the exact Ultrafast command description, choose only its disabled state, and re-inspect the enabled description without selecting it again. Keep the same composer identity, model, window and draft across the two steps; refuse to type over a selection or press Return without the exact enabled command entry. The fixed companion URL accepts no arbitrary model or text. Automated checks and installation do not establish live Codex acceptance; Computer Use refuses the Codex bundle in this environment.

# Compatibility notes

These observations describe the macOS Codex desktop interfaces the bar currently uses. They are implementation notes, not a public API promise.

## 1.3.4: release the floating window when its controls are hidden

On macOS 27.2.1, a native probe found that ordering a nonactivating all-Spaces panel out made it invisible while WindowServer kept it registered on all 17 Spaces. Closing and reusing that same panel was inconsistent across repeats. Closing and releasing it removed the native window and its Space membership on each of four repeats. Reopening with a new panel preserved its visible all-Spaces behavior.

The toolbar retains its view and model reading while off screen. It drops the native window and its child notice, then builds a new window when it needs to show again. The Voice jump button follows the same window lifetime while its controller keeps any command in progress. The process and keyboard handoff stay outside this lifecycle. Keep the distinction between hidden and released if changing the panel again.

This removes a verified source of stale window state. It does not identify exactly why macOS selected Model Bar during the reported Space switch after disconnecting displays and unlocking.

## 1.2.20: halve only the fixed pauses between switch actions

Ethan asked to halve the delay again after using 1.2.19. That installed version recorded 19 completed switches and one unconfirmed switch in the available log; the unconfirmed attempt stopped after user or window activity, not a proven menu-timing failure. Change the three fixed 75 ms pauses to 37.5 ms, reducing the fixed wait by 112.5 ms per normal switch. Keep the 8 ms character pacing, live menu readiness polling, focus/draft checks, and typed-ID/Return route unchanged. Automated checks and installation alone do not prove the shorter pauses work in every live Codex state.

## 1.2.19: a floating panel can take focus back during a search

The installed 1.2.18 log on 2026-09-28 showed three successful Sol/Astra switches and two failed Astra attempts in the same side chat. Both failures happened after the bar opened the inline menu and typed the model ID, but before Return. The next attempt found Agent Flow owning the keyboard again. That supports a mid-switch focus race; the older failure log did not record keyboard ownership at the exact failure, so it does not prove Agent Flow caused both failures.

When another process owns the keyboard while Codex remains frontmost, restore Codex focus only if no hardware key or mouse press occurred during the search. Re-read the same window and exact composer, remove only the bar's verified search text, close its menu if present, then retry the same typed-ID/Return route once. Do not retry when the user interacted, the composer changed, or the draft cannot be restored. Log keyboard ownership at the menu failure. Automated tests and a signed installation do not establish that the recovery works in a real Codex/Agent Flow switch; that remains unverified until a natural interrupted attempt occurs.

## 1.2.18: a non-activating panel can own keys while Codex stays active

On 2026-09-28, Ethan reported that switches typed the model ID but did not finish while Agent Flow's panel was open. Agent Flow's typing editor deliberately makes its non-activating panel key. A disposable three-process AppKit reproduction confirmed that the target remained frontmost while the panel owned the system-wide focused element. Repeating activation, activate-all-windows, activation-from-caller, AXRaise, AXFocused and process-targeted mouse clicks did not release that ownership. Do not replace actual keyboard ownership with an active-app or per-app AX focus check, or try to fix this state by adding delay.

The successful native reproduction activated a separate accessory app, then reactivated the target; system keyboard ownership returned to the target and the panel stayed open. Model Bar now uses that handoff only when Codex is already active but another process owns the keyboard, and verifies actual ownership before switching and at each composer-focus check. It preserves the typed-ID/Enter route and 75 ms pauses. Hardware input during acquisition cancels rather than reclaiming focus after the user moves away. No Agent Flow settings, recording lifecycle or source changes are involved. Native reproduction and automated tests are separate evidence from a live Codex/Agent Flow switch, which was not automated because Codex UI control is unavailable.

## 1.2.17: halve the confirmed route's settling pauses

On 2026-09-27, Ethan confirmed that 1.2.16 works after the catalogue and Custom-control fixes, then requested another halving of the delay. Reduce only the three fixed settling pauses from 150 ms to 75 ms, saving 225 ms when opening the menu. Preserve character pacing, live readiness polling, focus/draft checks and the typed-ID → Enter route. The 75 ms timing needs a user-triggered desktop switch; the earlier working timings remain documented below as recovery checkpoints.

## 1.2.16: recover when Codex labels the current model Custom

On 2026-09-27, the screenshot showed only GPT-5.5, Opus and Fable in Codex's picker, with the current control labelled `Custom High`. The bar retained Astra and Sol in its catalogue, but its live lookup logged zero model buttons and refused to switch. A real Codex Custom control is still a model control; recognising only named models made the bar unable to help leave this state.

Recognise exactly `Custom` or `Custom <known effort>` as a model control while keeping its model identity unknown. Continue to pair it with the focused composer, type the requested model ID, require all search results to identify that model and confirm its actual name afterward. Never treat Custom as a successful target selection. Preserve the user-confirmed 1.2.15 typing route and 150 ms pauses. Regression coverage rejects unrelated Custom-prefixed controls and verifies that Custom cannot satisfy target confirmation.

## 1.2.15: shorter settling pauses after live confirmation

Ethan confirmed the typing route works. Installed 1.2.14 logs at 17:53 UTC also show successful Astra, Sol and Opus switches, including restored drafts, in about 1.1–1.6 seconds. At his request, shorten the three fixed settling pauses from 250 ms to 150 ms (300 ms less fixed waiting when opening the menu). Keep character pacing, readiness polling, focus checks and final confirmation unchanged. Do not replace the now-confirmed typing route with another picker mechanism. Ethan subsequently confirmed that installed 1.2.15 works with the shorter delay and asked to remember this point (2026-09-26). Treat code commit `04cb2f2670b20a0090d53643675037dc0e7dce2a` as the user-confirmed working checkpoint: Control+Command+M, typed model ID, target-only result check, Enter, and three 150 ms settling pauses. Preserve this mechanism when making later changes; the earlier dropdown experiments were rejected.

## 1.2.14: one model can have several search results

The installed 1.2.13 attempt at 17:05 UTC typed the full Opus ID successfully. Its log then showed only Opus results: a recent configuration and a catalogue hit, each exposed twice by section parsing. The exactly-one-entry check rejected these valid results, removed the query and never pressed Return. This was a selection check failure, not insufficient typing delay.

Allow Return when the nonempty set of visible results all resolve to the requested model, and repeat that check after the existing 250 ms settling delay. Unknown titles or another model still prevent selection. Regression tests replay the exact four observed titles and reject mixed, empty and unknown results. This preserves the requested typing mechanism. Automated checks do not establish that the installed desktop accepted Enter; that still needs a user-triggered switch.

## 1.2.13: the typing menu moved to a portal

A read-only capture after the user's 1.2.12 failure found the focused AXTextArea deep in the chat and an open `Recent models` section under a separate portal attached near the outer web area. Its section still contained the expected AXButton entries. The old lookup searched only four AXParent levels from the input, so it could never find this open menu and stopped before typing. More time did not fix the wrong search scope.

Resolve the inline menu from the live window child tree, restricted to the focused composer's nearest web area. Do not use a nested browser's menu, a detached input, or ambiguous separate menu containers. The original adjacent layout and new portal layout use the same section parsing; typing, Enter, delays and draft cleanup remain unchanged. Regression fixtures cover the captured deep input/portal arrangement, the old layout, browser isolation, duplicate menus and plain text without menu buttons. This fixes a captured discovery failure; automated and passive lookup checks still do not prove a full user-triggered switch.

## 1.2.12: the updated shortcut selects a different interface

The running 26.924.22138 bundle registers two distinct commands: `composer.openModelPicker` defaults to Control+Shift+M and opens the redesigned dropdown, while `composer.openRecentModels` defaults to Control+Command+M on macOS and calls the inline `model` slash-menu handler. The user's keybindings file has no override for either. The previous rollback retained the obsolete shortcut, so it still opened the wrong UI. Source evidence explains the observed menu mismatch; a live successful switch remains a separate check.

Use Control+Command+M for the original inline typing menu, then always type the model ID and press Enter after a unique matching result is visible. Ethan specifically requested the typing mechanism with delays; remove numbered recent-entry selection. Preserve 250 ms pauses after focus, menu opening and search completion, and recheck user input and the menu before Enter. Do not reintroduce the dropdown adapter. Historical descriptions of Control+Shift+M below apply to the earlier desktop version, not the currently installed app.

## 1.2.11: restore the verified inline baseline

Ethan rejected the unsuccessful recent picker experiments and requested the known working version plus a delay. Restore ModelSwitcher from 1.2.8 (da62431), remove the 1.2.9 dropdown adapter and its tests, and remove the 1.2.10 opening diagnostics and extended timeouts. The only switching changes against that baseline are 250 ms pauses after focus and after the inline menu appears, with user-input checks after each pause. Keep the independently verified catalogue, composer and main-window fixes from 1.2.8. Do not reintroduce the discarded dropdown approach without new evidence and Ethan's agreement (task 01a0d315-7d5e-7be0-bc08-80626ca0729b).

Installed 1.2.8 logs show successful Astra, Sol and Opus switches on September 26, but also opening failures later; restoring it does not prove compatibility with the currently running desktop. The last 1.2.10 failure exposed an AXGroup focus chain and no AXMenu nodes after the timeout. The delay experiment did not resolve that attempt. The historical entries below document rejected attempts, not current switching behavior. All 53 remaining automated tests pass. Desktop switching still needs live confirmation.

## 1.2.10: pacing is an unverified mitigation

The user's next click after installing 1.2.9 still failed before either menu route was recognised. The installed attempt found the intended composer, sent the shortcut, and timed out; it never reached model selection. That proves the previous release did not resolve the reported case. It does not establish whether focus timing or menu discovery caused the failure. A passive follow-up capture observed ordinary navigation but no new toolbar attempt.

At the user's suggestion, allow 250 ms after focusing the composer and before selecting from a newly opened menu, then recheck focus/user activity and resolve live menu entries. Allow three seconds for the menu to appear, and give a dropdown selection 250 ms before closing it. Failed opening diagnostics now record only focus ancestry, menu identities, item counts and focus flags. These delays are a mitigation to test, not a proven root-cause fix; a successful automated suite or signed installation must not be reported as a successful desktop switch. Do not remove earlier catalogue, composer identity or draft protections based on this timing hypothesis. All 56 automated tests passed; the signed 1.2.10 app was installed and restarted. Live model switching remains unverified.

## 1.2.9: the shortcut can open two different model menus

On 2026-09-26, installed diagnostics showed the correct composer being located, followed by repeated “/model menu did not open” failures. Focus then belonged to an AXMenuItem and the modal menu temporarily hid the composer's model control, causing the following click to fail its initial lookup. The running app was `/Applications/ChatGPT.app` (26.924.22138), not the separate older `/Applications/Codex.app`; resolve the running executable before inspecting bundled renderer code. The running bundle contains both the inline Recent models/Matching models path and a dropdown handler for the same model-picker command. It is not evidence that the inline menu was removed.

After the shortcut, detect the focused dropdown as well as the inline menu. The dropdown's Select model item opens a list of model radio items; earlier layouts use a current-model submenu row. Match whole labels (including the UI's omitted GPT- prefix), ignore disabled entries and ambiguous matches, and confirm against the original composer after closing the menu. Keep dropdown actions bounded to its two selection steps and stop when the user interacts. Do not type search text or Return into a dropdown. Regression tests cover both menu layouts, stripped names, disabled and ambiguous matches. All 56 automated tests passed, and the signed installed 1.2.9 executable matches the built artifact. End-to-end desktop switching still requires a user click because Computer Use rejects control of Codex itself.

## 1.2.8: computer-use previews are not task windows

The user captured the bar underneath a floating computer-use preview on 2026-09-26. The tracker chose the frontmost layer-zero Codex window at least 480 by 360 points, allowing a large preview to displace the actual task window. Size and front-to-back order alone do not establish window ownership for the bar.

Resolve Codex's `AXMainWindow` on the existing AX queue, then match its top-left bounds to an on-screen CoreGraphics window (allowing two points for rounding). Keep the 30 Hz CoreGraphics follow for that window. When Accessibility is granted but the main window cannot be resolved, hide rather than falling back to the preview. Before the first Accessibility grant, preserve the existing window-list selection so the permission action remains reachable. Regression fixtures cover a frontmost preview, switching to a smaller main task window, missing/off-screen main windows, rounding and the initial permission flow. Anchor-change diagnostics record only the window ID and selection source. Installed 1.2.8 diagnostics matched the live main window, the installed executable matched the signed build, and Computer Use visually checked the bar. The preview ordering is covered by regression fixtures; a live floating-preview reproduction was not completed.

## Model catalogue after login

On 2026-09-25, the running bar saved a GPT-only `model/list` response while Codex was signed out or reconnecting. It hid Opus and Fable and showed GPT-5.6 models that the Claude bridge normally hides. After login, Codex's own `~/.codex/models_cache.json` listed Opus and Fable again and marked GPT-5.6 hidden; a fresh standalone `app-server` request also returned the Claude models. The bridge was healthy throughout inspection, so its startup was not the demonstrated cause.

Use Codex's shared model cache for catalogue observations, with a standalone `app-server` fallback when the cache is unavailable. Watch it for changes so sign-in updates appear without restarting the bar. Merge observations into the bar's saved list rather than replacing it (see the 1.2.6 finding below). A regression test starts with an older GPT-only bar snapshot and verifies that the shared cache restores Claude and explicit hidden-model visibility.

### 1.2.6: a shared-cache omission is not a removed model

On 2026-09-25 the user captured a bar showing only Opus and Fable while the Codex composer visibly used GPT-6 Sol High. At inspection, `models_cache.json` omitted all three GPT-6 models; a later rewrite restored them. The bar had persisted the smaller list over its own full snapshot. Because the same catalogue recognises model-button titles, the omission also made a focused Sol composer unrecognisable and produced `models=0` / `unpaired-focused-input` switch failures. The user's hidden choices still contained only GPT-5.5 and Luna. No evidence identified which process wrote the incomplete snapshot.

Retain previously observed entries and their order when a refresh omits them, including across bar restarts. Update metadata and explicit hidden flags for entries actually present, and keep user show/hide preferences separate. Serialise catalogue refreshes and atomic persistence. Log observed, retained and displayed model IDs so catalogue loss can be distinguished from an AX focus failure without recording chat content. A regression replays a full four-button catalogue followed by a Claude-only snapshot, verifies Sol title/effort recognition, and restarts the service while that partial snapshot remains. Another test verifies explicit hiding and reasoning metadata updates still apply.

The installed 1.2.6 runtime subsequently observed repeated real cache omissions of GPT-6 and logged those entries as retained, with the same four visible models before and after. A Computer Use inspection of the companion bar itself showed Astra, Sol, Opus and Fable with the reasoning slider. This verifies retention through the actual failure trigger without injecting a cache change into Codex or driving its protected UI.

## Codex's `/model` menu

In Codex desktop 26.917, Control+Shift+M opens the composer's `/model` menu without changing the draft. Number keys choose the first three recent configurations while the menu's search is empty. To find another model, the bar types the model id into the focused composer, waits until the menu exposes exactly one matching entry, and presses Return. The menu consumes Return and clears its search when selection succeeds. Accessibility `AXPress` and process-targeted clicks did not reliably choose menu entries in this version.

Escape closes an open menu but leaves typed search text in the composer. The bar removes its own search with Backspace only when the composer differs from its earlier value by exactly those characters. Synthetic keys stop when the user has typed recently; this avoids interleaving with live input. `ComposerText` tests cover the cleanup rule.

## Selecting the right task

Codex can show more than one composer. A model-button title alone cannot identify the task receiving keyboard input. The bar prefers the composer whose message box has keyboard focus and rechecks that focus as Codex moves between tasks. The current-model highlight follows that composer.

A newly opened extra Codex window was not a reliable live-test target in the observed desktop build: its web Accessibility tree could remain incomplete, and a task deep link opened the primary window. Live tests should identify the exact open task and verify the resulting model while preserving any in-progress draft.

The 1.2.3 regression fixtures cover main/side focus, a native picker temporarily holding focus, replaced model buttons, and detached composers whose AX parent and title remain readable. Resolve the focused composer first; retain a previous composer only while it remains in the live tree. An unrecognised focused text area must never redirect an action to a remembered input. Multiple unpaired inputs are ambiguous, not a reason to choose the first one. Check focus before each synthetic key, including cleanup, and confirm against the same composer's freshly located button.

An input with many attachment/control nodes can exceed a small subtree scan budget. A failing fixture with 220 neighbouring nodes demonstrated that returning unknown immediately misses a valid focused composer. The resolver now starts from a bounded live window scan rather than a small ancestor search; do not substitute the previously focused side task.

### 1.2.4: real Chromium focus differs from simple tree fixtures

Persistent diagnostics from the installed bar showed `AXParent`/`AXChildren` are not reciprocal across some flattened web groups. The 1.2.3 parent-membership check rejected live inputs and invalidated its own cache continuously. Discover composer/model pairs from the current window's children, then match the current input directly. Reuse a remembered input only if the live scan still finds that same paired input. This keeps the detached-node protection without requiring reciprocal parent links.

During a real side-task transition, the app reported an `AXGroup` as its focused element while one of two message inputs still reported `AXFocused=true`. Version 1.2.3 rejected that as ambiguous. When app focus is a container, accept exactly one focused input; if that input has no model control yet, stop rather than borrowing the main task's control. Keystroke focus checks use the same container/flag rule and reject any other focused text area.

The logs also recorded a newly focused side input before any model control appeared. A switch now gives that exact focused input up to one second to expose its model button. If the user moves focus during that wait, it does not retarget the other input. Fixtures cover flattened parents, container focus, conflicting flags and an unpaired focused side input. Live focus logging verifies these states during normal use; direct automation of Codex remains unavailable in this environment.

Keep the last paired input identity across a temporary render gap, separately from the current read result. The next lookup must rediscover that input in the live window before using it, and a different focused input still wins. Clear the remembered identity when the window changes.

### 1.2.5: side inputs can be replaced during confirmation

The installed 1.2.4 log captured a recent-model selection after which the original side input stopped exposing its role and left the live tree. The old confirmation checked focus on that retained object before performing another lookup, so it could not discover a replacement. The other composer already used the requested model; its title was not evidence that the side task switched. In a separate search attempt, the log confirmed Sol in the original focused composer, then reported failure because the later draft read differed. That input was replaced shortly afterward. These are distinct verification failures; neither log proves that the search text actually remained in the draft.

During confirmation, read the live tree first. Capture the input's live child-tree ancestors shared with its model control and containing no other input. A replacement can be matched only through a surviving exclusive ancestor, in the same active window, with focus, and without a new hardware key or mouse press. Do not infer continuity from matching models, window geometry, element order, or stale AX parent links. The same confirmation is used for reasoning steps. Allow a bounded five-second render gap and stop when the user interacts.

Treat an unreadable AX text value as unknown, not an empty draft. Only report leftover search when the readable value proves exactly that insertion. Model confirmation and draft cleanup are separate facts: a confirmed model does not become a failed switch merely because a later draft read is unknown or changed. Never backspace into a replacement input or after intervening user activity. Regression fixtures replay the side disappearance, reject the other already-matching composer, accept a replacement in a surviving scope, and reject stale/shared scopes. Result tests cover the confirmed-model/unverified-draft case.

Direct automation of Codex remains unavailable in this environment; fixtures and passive installed diagnostics are the available verification surfaces. Scope continuity must be recorded on a real replacement before claiming that path passed live.

### 1.2.7: user input after an applied switch is not a failed switch

Between 15:35 and 18:35 UTC on 2026-09-25, the installed 1.2.6 log recorded seven "Codex did not confirm the new model" failures, all stopped with `user-or-window-changed`. In six, the first confirmation read already showed the requested model on the original, unreplaced input in the same context. A hardware click or key press then arrived during the roughly one-second attempt, and the bar reported "Failed to switch" for a change Codex had applied. The seventh had lost its input (`input=none`) and remains a genuine unconfirmed attempt.

A model switch presses no keys after its final choice, so its confirmation may read the original input once after user input and accept that input's own button (focus not required). A replaced input still needs a surviving scope, focus and no user input. Reasoning steps keep the strict rule, because a later step would press another key and a click on another task can leave the same input showing a different chat. After user input the confirmation performs that single read and stops; it never keeps polling. `ModelSwitchResultTests` covers the original, replacement, reasoning and wrong-model cases.

### Local diagnostics

Keep persistent bounded diagnostics in `~/Library/Logs/Codex Model Bar/diagnostic.log`, with one rotated previous file. Record startup version/build, attempt IDs, phase/result, elapsed time, model/effort, opaque AX identities and focus-resolution decisions. Do not log drafts, conversations, task titles or individual user keystrokes. Tests cover restart persistence, single-line entries, private permissions and bounded rotation. Existing macOS unified logs were enough to distinguish a composer lookup failure from typing cancellation, but did not reveal why the input was rejected.

Keep one watcher read in flight and discard results from an older focus/window revision. Slow AX walks must not accumulate behind a timer or overwrite a completed model change. Focus notifications request a fresh lookup; periodic polling still detects changes made through Codex's own picker. A successful switch returns both model and effort so the bar does not temporarily reset its slider to unknown. Retain hidden catalogue entries for recognising an existing task even though their buttons stay hidden.

## Reasoning effort

Codex desktop 26.917 exposes each model's `supportedReasoningEfforts` and `defaultReasoningEffort` through `model/list`; its on-disk cache uses `supported_reasoning_levels` and `default_reasoning_level`. The composer's model button title includes the current effort (for example, `Opus 5.5 Extra High`). Match the model name first, then parse the remaining effort label; a missing label is unknown, not proof of the model's default.

The installed Codex renderer has `composer.increaseReasoningEffort` and `composer.decreaseReasoningEffort` commands. User-assigned keys live in `~/.codex/keybindings.json`; do not assume a particular shortcut is available. The bar reads compatible bindings, sends them only to Codex's process, and checks the model button after each step. A model can expose different levels than another model, so the slider's tick count follows the current model's catalogue entry.

The bar's natural width can change even with a fixed slider width: the reasoning label varies between short and long levels, and a selected model button changes from regular to semibold text. Reserve the longest reasoning label width and each model button's widest font state. For a ticked `NSSlider`, set continuous updates for the preview label, then commit once when pointer tracking ends; committing on every drag event would send repeated shortcuts to Codex.

## Layout and pointer regression checks

On 2026-09-25, cycling an actual AppKit bar through natural, narrow, and restored widths with status messages reproduced model buttons collapsing to zero or two points. Width-only assertions had missed this. Compute the natural width from fixed control measurements, independent of the currently compressed layout. Lay out every model explicitly and use the reasoning area for status messages. The regression test checks every button's frame as well as the unchanged natural width.

In an isolated native window, the old slider's `super.mouseDown` returned after its initial action; a subsequent knob drag did not update the label or commit. Handle pointer down, drag, and up explicitly, map positions to the native tick geometry, preview while dragging, and commit on release. Cancel a drag when its model or focus context changes. Automated tests verify intermediate labels, one commit on release, and cancellation; manual native tests verify knob drags with different tick counts, external selection changes, narrow/restore layout and status recovery. The temporary window uses the production BarView; it is not the installed interface. Direct automation of Codex's own main/side windows was unavailable in that testing environment, so the focus-routing checks use tree fixtures rather than claiming a live end-to-end pass.

## 1.2.23: speed buttons use state-aware typed slash commands

On Codex desktop 26.1002.52244, the bundled `l3e` speed submenu gives its trigger the accessible label `Speed {speed}` and calls `onSelectServiceTier(item.value)` unconditionally. Its Standard, Fast and Ultrafast entries are explicit setters. The `trt` slash-command handler instead sets `selected ? null : tier`, so invoking an already selected `/fast` or `/ultrafast` turns it off. The initial menu adapter failed to find that control on Ethan's live desktop. In 1.2.23, Ethan explicitly chose the typing route; read the slash command's state and avoid toggling an already selected tier. Do not reinstate the rejected picker fallback.

Keep the speed action tied to the same live composer and unchanged draft. Slash discovery stays in the input's nearest web area, skipping nested Computer Use/browser web areas. In 1.2.23 the command was retyped to confirm its updated description; this was removed in 1.2.24 after the slow repeated typing failure. The icons are actions and do not invent a cached current tier. Unsupported choices come from Codex's enabled command entries, not a hard-coded model whitelist. The installed renderer labels Fast's disabled command `1.5x speed, increased usage`, not the initially assumed `more usage`. Require the native descriptions, not a bare Fast/Ultrafast label.

The 1.2.23 wheel implementation stepped through available tiers and queued each request on the existing AX queue. This produced stale repeated typing on Ethan's desktop and was superseded by the direct-command behavior below. Hardware input after admission cancels the action. The current native slash commands have `requiresEmptyComposer: false`, so command processing must restore the original draft instead of sending or clearing it.

All 68 automated tests passed, including exact command-state descriptions, rejected unrelated controls, wheel endpoints and supported tiers, button callbacks and narrow layouts. Manual checks used the production BarView in a separate native test window on the MacBook display: the double bolt rendered and the Fast button dispatched. The fixture logged `trusted=false` and no keyboard-owner PID, so its typing path correctly stopped at the focus check; its draft remained intact and no message was sent. This does not qualify the installed typing sequence. Direct Codex automation was blocked by Computer Use, so native command acceptance still needs a user check.

## 1.2.24: insert each speed command together, without focus stealing or stale replay

The previous speed route refreshed the entire composer lookup before every typed character and every cleanup key, then ran initial, filtered and confirmation queries. Live diagnostic entries showed a Fast action taking about 13 seconds and a Standard action taking about 8 seconds. Ethan rejected the slow repeated typing and asked for one complete `/ultrafast` command on wheel up, one `/fast` on wheel down, followed by Enter. Preserve that distinction: toolbar icons select a target tier; mouse commands invoke the toggle directly. Do not restore tier traversal, character-by-character speed insertion, repeated confirmation queries or speed-path app activation (task 01a0d315-7d5e-7be0-bc08-80626ca0729b).

Reuse the existing private process-targeted Unicode events, now with the entire command in one down/up pair. Keep the clipboard untouched. Require the exact live filtered command, same input/model/window, no user interaction and only the owned insertion before Return. Wait for filtering instead of rejecting the previous unfiltered snapshot. After Return, restored draft proves command consumption, not the final tier; report a request and do not type a second query to claim confirmation. Cleanup only removes the proven query from the unchanged input, and no longer refreshes the full tree per Backspace.

Wheel release cancels queued work through the fixed payload-free `speed-cancel` endpoint. It must not erase an already-started quick ratchet; that transaction can finish only while focus/draft stay valid. Queued requests expire after 0.5 seconds and mouse insertion/Return stop after two seconds from arrival. This trades stale replay for logged cancellation under overload; do not claim all rapid ratchets execute. Toolbar requests supersede older toolbar requests. Test the real whole-command event contents, cancelled queued requests, expired requests and strict release URL parsing without posting events to Codex. Native acceptance remains unqualified where Computer Use denies Codex and the isolated typing fixture lacks Accessibility access.

## 2026-11-05 — Keep the normal toolbar position when a HUD clears it

Use actual window bounds to decide if the normal bar position is clear. A shrinking HUD can stop covering the bar while its four-point placement margin still overlaps; treating that margin as obstruction briefly sends the bar to the left edge. Reserve the margin for choosing an alternative position. The overlapping, shrinking and removed-HUD transition has regression coverage; all 158 Swift tests passed. Native recording-stop visual acceptance remains separate from automated geometry checks.

## 2026-11-05 — Preserve release-runner identities and separate signing approvals

- Keep GitHub Actions' bundled per-runner Node and supported install/update layout. Runner self-update replaces `runsvc.sh`; its macOS update repair looks for `externals/node24/bin/node`. Do not share, rename, re-sign or patch that vendor runtime to change consent prompts. Ordinary Model Bar versions should reuse the existing runner identity. The first new identity needs its own approval; later jobs on this runner proceeded promptly after approval.
- Keep build/runtime tools outside Documents, Desktop and Downloads unless required. The investigation found only absolute runner PATH entries, with none resolving into those protected folders; the exact Documents access remains unknown. Do not invent a PATH repair or promise that runtime updates can never prompt again.
- Future app-owned background helpers and permission dialogs should identify Model Bar clearly when safely achievable. `process.title` changes a process-list label, not a verified native consent name. Use a real signed, named app/helper identity when already building an app-owned helper; do not introduce a shared helper framework or modify vendor Node solely for naming. No safe small dialog-name fix was verified.
- Keep Model Bar's Sparkle private key separate in Keychain, retaining pinned checksum-verified tools, its own `--account`, and public-key equality checks. The two observed `generate_appcast` prompts were initial approvals for different app keys; both received Always Allow. Lost approval for an unchanged key/tool pair was not proven. Do not broaden key access or export private keys.
- Ethan subsequently requested straightforward signing-tool reuse across his maintained apps. The release workflow now compares a persistent Sparkle 2.10.1 tool copy with the freshly verified SDK before invoking it. Preserve separate app keys and the existing approval; do not trigger a redundant public release merely to test consent.

The initial investigation changed neither app behavior nor release tools. The later requested tool reuse is documented below.

## Signed app updates (2026-11-05)

- Embed Sparkle.framework in Contents/Frameworks and add @executable_path/../Frameworks to the executable rpath. Verify the final bundle with --check-packaged-launch; a successful Swift link and codesign verification alone do not prove it loads.
- Ad-hoc test packages must not enable hardened-runtime library validation. Developer ID release signing re-signs Sparkle's nested helpers, then its framework and the outer app with the same identity and a timestamp.
- Release signing accepts only the CI archive whose SHA-256 and source commit match its receipt. Apple must accept notarization, and the final archive must retain a validated stapled ticket before generating the signed feed. Signing keys remain in Keychain.
- Model, reasoning and speed completions already return on the main thread after their busy state clears. Resume a postponed updater relaunch there; keep existing keyboard timing, focus restoration and cancellation paths intact. The relaunch guard has offline tests and must not be tested by sending real chat actions.

## 2026-11-05 — Accessibility grants can retain an old signing identity

A toolbar Accessibility row was enabled, but its saved code requirement still named Apple Development. The current Developer ID release failed that exact requirement; the retained previous development app passed. The toolbar's untrusted result was correct, rather than a missed permission poll. Switching signing families needs a refreshed grant for the actual installed app; a restart alone does not change the saved requirement.

Local builds now prefer Developer ID when available, matching the public release family instead of switching back to development signing. Explicit `CODEX_MODEL_BAR_SIGN_ID` overrides and the CI ad-hoc build remain unchanged. Keep an appropriate development/ad-hoc option for machines without a Developer ID certificate; do not bypass macOS consent or edit its privacy database to repair the transition.

The native remove-and-re-add repair saved the current Developer ID requirement, which the installed app then satisfied. The existing toolbar process cleared its permission warning without restarting; do not require a Codex or bridge restart for this identity refresh. This verified permission recovery, not new acceptance of model, speed or reasoning actions.

## 2026-11-05 — Reuse checksum-verified release signing tools

Release workflows invoke the signing host's versioned Sparkle copy at `~/.local/share/sparkle-tools/2.10.1/bin`, after comparing it with the freshly downloaded, checksum-verified SDK. Provision this directory during signing-host setup; a missing or mismatched copy blocks signing instead of invoking an unverified or disposable helper. Keep per-app Keychain accounts and public-key checks. Reusing identical tool bytes does not promise approval survives a tool upgrade or a changed key.


## 1.2.72: native speed cycles and shared configured shortcut reader

Codex 26.1103.41825 / build 25679 registers `composer.toggleFastMode` as Cycle speed with no default binding. The renderer advances `(index + 1) % options.length` through Standard plus offered Fast/Ultrafast tiers. It has no reverse direction argument. `composer.cycleReasoningEffort` wraps, while increase/decrease clamp; retain the latter for the slider and wheel.

Normal speed now uses PID-targeted private native key pairs from the same focus handoff as reasoning. Repeating the requested tier still toggles Standard; mouse up/down retain Ultrafast/Fast toggle meanings. Native steps reuse the passive estimate and catalog order, with the old 100 ms gap only between two presses. No text, Return, pasteboard, new confirmation read, retry or added padding. Partial cancellation records already-posted steps. Model typing keeps its existing pacing, keyboard-owner guards and recent-model command.

The full picker remains Control+Shift+M; recent models remains Control+Command+M. No saved or native menu-key-equivalent override established Option+Command+M. The full picker has no demonstrated model-search speed benefit. The speed-cycle binding is a local choice, not a hard-coded transport; the shared reader loads current bindings each request and resolves letters through the active native layout (including Command remapping). Recorder-prefix audit found the local modifier-only recorder uses Control+Option+Shift, so Control+Shift speed chords do not complete it; event transport emits no global modifier prefix.

Validation and installed/public release evidence are maintained in the task's final report; isolated handler execution and event-sink tests are not claims of live Codex or physical mouse acceptance.

## 2026-11-08: new Mac setup needs real shortcuts and a real Claude route

Installing a signed bar does not supply Codex's optional reasoning/speed bindings: the M1 logged missing-native-binding and “Set reasoning shortcuts in Codex”. Setup now adds absent commands using the verified M5 chords, retaining disabled/custom entries and chord conflicts. Fixtures cover empty/idempotent setup, unrelated voice bindings, null keys, semantic chord collisions and malformed files. This adds no per-action delay or verification and leaves native input behavior unchanged.

The M5's Opus 5.5 and Fable 5.1 entries come from claude-in-codex, not from Model Bar's cache. New setup detects Claude Code and uses that project's pinned installer; existing services and successful opt-out state remain untouched, and no credentials move between Macs. The bridge checkout must stay at its retained path because launchd runs it there. Codex must reload for its new provider/model catalogue; do not restart it during an active Voice call.

## 2026-11-14 — Prefer the side of Agent Flow toward Codex's centre

Ethan requested that a Flow panel right of the Codex window's centre put the custom bar on its left, and a panel left of centre put the bar on its right. Compare the two window centres in the existing Cocoa coordinate space, separately for each Codex window. Measure the preferred left anchor using that candidate's actual wrapped width so a narrow strip remains flush beside Flow. Keep the existing bottom-edge distance, fewer-row preference, obstacle checks and clear-normal-position restoration. This supersedes the fixed right-side preference from November 2. Task: `01a0d315-7d5e-7be0-bc08-80626ca0729b`.


## 1.2.83: choose Matching models to preserve chat settings

Codex 26.1111.21308 can show a recent preset and a catalogue result for the same model after a search. The recent row applies its stored model, reasoning effort and service tier. The catalogue row passes no service-tier override and forwards the chat's existing reasoning effort when the target offers it. This distinction explained a Standard-to-Ultrafast change on a GPT-6.1 Sol to GPT-6.2 Sol switch. Matching the model name alone did not distinguish the rows.

Keep the typed search and its exact-target guard. When a recent row is highlighted, use the popup's native Down navigation and wait for the selection to advance. Choose only a confirmed row in Matching models when recent presets are present. With catalogue results alone, the existing fast path needs no navigation. Selecting a model does not need an automatic speed toggle. The explicit Astra Ultrafast action still uses its existing separate speed step.

## 1.2.84: check the bundled bridge on a fresh install

The model bar reads the Codex catalogue, while its fresh-install script pins a bridge revision. A Mac with a separately maintained bridge can show newer models even when the public installer points to an older revision. When auditing a release, check the bundled pin and its model defaults separately from the local catalogue. Updating the pin affects fresh setup. The installer preserves existing services and completed setup markers. Gemini 4 Neon uses the bridge's optional Antigravity setup.

## 2026-12-05: clean-user Claude setup needs a packaged bridge

The exact signed, stapled build 65 silently skipped setup on an empty home. A signed download and a healthy bridge on the developer's Mac did not establish the first-run experience. Build the pinned bridge, locked dependencies and signed Node payloads into the app. Install an architecture-specific copy to an independent Application Support path so an app update cannot invalidate launchd’s executable or source paths. Let Claude Code handle sign-in, preserve existing services, and share the bridge’s sole route installer. A clean-home health check proves the runtime and model catalogue work without user-installed package tools. Authentication and a real model turn require separate acceptance.

## New Voice chats and the speed menu

A closed model button can expose the exact model and effort while the speed menu has no readable selection. The H Chat startup request can explicitly negotiate model and reasoning only. Inspect, apply and verify require the same mode and exact original selection. Leave speed unobserved and unchanged. Keep full tier and display checks for older requests, explicit speed actions and speed history. A saved effort does not prove what the first turn used.
