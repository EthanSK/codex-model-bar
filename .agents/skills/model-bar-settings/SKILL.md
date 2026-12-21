---
name: model-bar-settings
description: Keep Codex Model Bar’s Settings window complete when adding, changing, removing or reviewing toolbar right-click actions, submenus, saved preferences or Settings controls. Check menu and window coverage, shared owners and persistence.
---

# Model Bar Settings

Everything in the right-click menu should be there in the Settings window. Backfill missing controls in the same change.

## Continuous improvement

Keep [feature intent and checks](../../../FEATURES.md) current. Where Skill Factory is installed, read and follow its shared `references/continuous-improvement.md`. Keep verified checks here and app behaviour in the source.

## Skill usage announcement

Say briefly that you are checking the right-click menu against Settings before applying the skill. Use the user's preferred announcement format where installed.

## Check both surfaces

1. Follow [the project checks](../../../AGENTS.md#testing). Read the actual toolbar menu from [AppController](../../../Sources/CodexModelBar/AppController.swift), including nested and dynamic items. Trace each leaf to the control a user can reach in [Settings](../../../Sources/CodexModelBar/SettingsWindow.swift). The Settings launcher is the window itself. Check what the version row does, not just what it says.
2. Use one preference and one action owner. Reuse row titles and option types. Include enablement, disabled states, opt-outs and the original toolbar’s window. Changing visibility must never select a model or send a message.
3. Run `swift test --jobs 2 --scratch-path .build.noindex --filter SettingsWindowTests` and the affected feature tests. Exercise a new item against the real menu and rendered row groups. Check the action as well as its label. Never weaken the coverage test to accommodate an omitted control.
4. Verify that edits reach the other surface and survive reopening. Check the installed window at normal and minimum size when safe. Test consequential actions such as Quit, login and provider setup with isolated owners. Report automated and live results separately.
