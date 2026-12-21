# Model Bar preferences

- Before adding, revealing or rearranging model buttons, follow [model-bar-button-order](.agents/skills/model-bar-button-order/SKILL.md).
- Before changing the right-click menu, Settings or a saved control, follow [model-bar-settings](.agents/skills/model-bar-settings/SKILL.md).

## Preserving features

- Before changing behaviour, read [Feature intent and regression checks](FEATURES.md). Keep each feature's intent clear and test the interactions it shares with other features. When adding or changing a behaviour, update its entry and regression checks together. Report installed behaviour separately from automated tests.

## Testing

- Run `swift test --jobs 2 --scratch-path .build.noindex`; add `--filter <TestClassOrMethod>` for a focused change. The test targets are in `Package.swift`; `README.md`'s Develop section describes their coverage.
- For Claude setup or installation changes, also run the isolated checks from `.github/workflows/check.yml`: `python3 Tests/setup_claude_test.py` and `PYTHONDONTWRITEBYTECODE=1 python3 Tests/install_app_test.py`. `zsh scripts/build-app.sh --no-install` builds a candidate without replacing the installed app.
- After an authorized installation, check the affected toolbar control, placement or saved choice in the installed app. Posted keys are an attempt, not proof that Codex accepted them; observe the result separately. Protect drafts and active chats; do not send a real model turn just to test toolbar changes.
- For window tracking, timers or Accessibility changes, repeat focus/window transitions and check that windows, observers and diagnostic logs remain bounded. Automated AppKit fixtures do not prove live Accessibility behaviour.
