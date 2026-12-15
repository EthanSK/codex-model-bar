# Model Bar feature intent and regression checks

Start with the row you are changing. Check every other row that shares its keyboard, mouse, window, composer or settings. The [README](README.md#use) describes the controls. This file records **what must keep working and why**. Test names below are filters for the [normal test command](AGENTS.md#testing).

## Working in a chat

| Feature | Behaviour to preserve | Automated checks |
| --- | --- | --- |
| Keyboard scrolling | Read a little farther without moving the pointer or losing the draft. Left Command + ↑/↓ scrolls the focused conversation from Codex or Agent Flow's typing box. A tap moves a little over several frames. A hold starts just as smoothly and ends on release. No first step on key-down or catch-up burst. | `ArrowScrollTests` |
| Typing and shortcuts | Every ordinary key goes through once, including paste, repeats, punctuation and spaces. Plain arrows keep message history. Right Command alone retains normal behaviour. Remapped arrows work when Left Command is also down. Never bind raw W/S. Leave unknown targets alone. Only consume a verified shortcut, its repeats and release. | `ArrowScrollTests`, `CodexShortcutsTests` |
| Pane focus | Clicking main or side chat text should ready **that pane**, even from neither input focused. Let a double-click, triple-click or drag finish first. Preserve controls, selected drafts, typing and newer clicks. On app return, restore only the same proven editor. Only one component may write Codex click focus. | `PaneClickFocusTests`, `PaneClickGestureTests`, `PaneClickFocusHandoverTests` |
| Selection and Agent Flow | Keep both mouse edges intact. Agent Flow captures the selection and returns its own typing cursor. Model Bar keeps the underlying Codex destination. Protect a pre-dictation selection for 3 seconds from release while Flow is idle. During capture allow 300 ms or use a matching live receipt. A double-click still gets 300 ms to become a triple. A restart may miss the start notification. A matching receipt proves only that gesture. Stop or newer input cancels pending focus. | `PaneClickGestureTests`, `PaneClickFocusTests`, `ArrowScrollTests` |
| Composer outline and countdown | Show the real destination, including during Flow typing. Follow focus, first appearance, resizing and corners. Respect saved colour, glow and visibility. Hide when the destination disappears. The selection countdown belongs only to the relevant bar and respects Reduce Motion. | `ComposerOutlineTests`, `ComposerOutlineStyleTests`, `PaneClickGestureTests` |
| Windows and placement | Keep one nearby strip per eligible task window. Wrap beside an overlapping Flow panel. Avoid previews, hidden Spaces, unrelated apps and stale readings from another window. | `WindowTrackerTests`, `BarWidthTests` |

## Controls, providers and updates

| Feature | Behaviour to preserve | Automated checks |
| --- | --- | --- |
| Catalogue and visibility | Refresh new models into their family using the [ordering rule](.agents/skills/model-bar-button-order/SKILL.md). Curated defaults give a fresh install useful choices. Preserve explicit show/hide choices on update. | `ModelDefaultsTests`, `ModelCatalogServiceTests` |
| Model switching | Change the intended open task. Preserve its draft, speed and reasoning where supported. Cancel on changed input. Clean up only owned search text. Never send a turn. A displayed selection cannot establish the model used by an earlier turn. | `ModelSwitchResultTests`, `ComposerCleanupTests`, `ModelMenuLocatorTests`, `CurrentModelWatcherTests` |
| Speed, reasoning and mouse controls | Use the configured native shortcuts and the current pane. Speed cycles once. Reasoning moves directionally and stops at the ends. Respect disabled bindings, cancel stale mouse actions and restore a borrowed keyboard only while still owned. | `SpeedSwitcherTests`, `ReasoningSwitcherTests`, `ReasoningDragTests`, `MouseShortcutTests` |
| Claude and Gemini | The bar remains useful before sign-in. Explain missing prerequisites. Pick up a later eligible Claude Code or Antigravity login through the bridge. Keep native models, existing routing choices and credentials intact. | `AppSetupTests`, `Tests/setup_claude_test.py` |
| Voice navigation and setup | Show the existing call through H Chat. Never start a replacement. Bind changes to the exact call, window, title, composer and original choices. Treat ambiguous or missing evidence as a refusal. Apply at most once, then verify without selecting again. Keep first-turn effectiveness separate. | `VoiceChatJumpTests`, `HChatVoiceIdentityTests`, `VoiceSetupOperationTests`, `VoiceSpeedCommandTests` |
| Settings and menu | The cog reuses one Settings window. The right-click menu uses the same saved choices. Keep optional features independently switchable, including scrolling and click focus. The version row reveals the toolbar. Direct actions stay direct. Preserve login and update choices. | `SettingsWindowTests`, `ArrowScrollTests`, `AppUpdaterTests` |
| Installation and updates | Preserve the running user's preferences, bridge, active work and keyboard. Defer replacement during active actions, recording or Flow typing. A momentary keyboard return to Codex does not end a Flow session. Verify the loaded app and single focus owner after replacement. | `AppUpdaterTests`, `Tests/install_app_test.py`, installed checks below |

## Required interaction checks for input changes

1. Exercise the real keyboard handler with ordinary text keys, modifiers, paste, history and held repeats. Check one session listener even with both apps present, zero keyboard listeners when off, and no mouse events in its mask. Keep the existing read-only click observer independent.
2. Test both directions, tap, hold, reversal, release, slow frames, loss of target and another click. In an isolated native scroll view verify small frame deltas, final travel, the untouched neighbouring pane and unchanged foreground.
3. Cover both panes starting with neither input focused. Include single, double and triple clicks, drag, a selected draft, a click on a control, a new key, a recording stop and a bar restart mid-session.
4. With normal use or an authorised hands-on check, verify typing appears once in each editor, a selection reaches Flow and the typing cursor returns, and one shortcut produces one smooth movement in the intended pane. Check the opt-out in Settings and the menu. Never inject text into a live draft for a test.

For an incident, add a regression test at the failing boundary. For a new feature, add the behaviour, the interactions it must leave alone, and a test in the same change. Keep test names current. Record source, automated results, installed version and live observations separately. A passing synthetic test cannot certify physical input.
