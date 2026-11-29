---
name: model-bar-button-order
description: Keep Codex Model Bar buttons grouped and ordered when adding or revealing models, adding generations, restoring order after a catalogue refresh, or reviewing button-order changes. Use the provider/model-family groups, smallest to biggest within each group, then oldest to newest for ties. Does not choose a chat's model or decide visibility.
---

# Model Bar button order

Keep the model buttons in a predictable order as the catalogue changes.

## Continuous improvement

Preserve explicit user preferences during the same task, with their wording, scope and useful reasons; do not turn curiosity or a task-only choice into a lasting default. For agent-discovered lessons, add only verified guidance whose likely future use, saved work or prevention of a serious mistake justifies its maintenance. Skip guesses and isolated incident facts. Make qualifying improvements in this task, refine existing guidance, validate affected behaviour and the skill, and keep conditional detail in linked references when useful. Preserve manual edits; exclude secrets, private history and transient runtime state. Mark agent-initiated material changes beside the guidance with `Self-improved — YYYY-MM-DD`, a reason and evidence; keep user-requested changes distinct.

## Skill usage announcement

Before skill-directed action, tell the user this skill is active and briefly why, using their response-preference format when available. Preserve explicit silent-use exceptions.

## Ordering rule

User-requested — 2026-11-29: always group the models together by provider; smallest to biggest within their group, then oldest to newest for the tiebreaker. Newer models go farther right when size/class is tied.

- Keep the visible groups in the requested order: **GPT, then Opus, then Fable**. Keep Gemini as its separate existing group afterward. Opus and Fable are separate button families from the same provider; these group names do not imply different companies.
- Within each group, order the smaller/lighter model class before the larger/heavier class. Use known catalogue or provider descriptions of relative classes, not invented parameter counts or an assumption that newer means bigger. Size/class takes priority over generation.
- Within the same class, put the oldest version on the left and the newest on the right. Compare versions numerically, not as strings. Preserve existing relative order for otherwise equal entries.
- Current GPT illustration: **Terra 6.1 → Sol 6.1 → Sol 6.2 → Astra 6.2**. This uses the catalogue's efficient Terra, general-purpose Sol and most-capable Astra descriptions; it is not a permanent version list. A newer Sol still precedes an older Astra under this rule.
- Preserve explicit show/hide choices. Reordering alone never reveals, removes, replaces or selects a model. Preserve each model's routing and settings.
- For a new family or genuinely unknown relative class, inspect the current catalogue and authoritative provider material. If the class remains unknown, preserve its existing relative placement and report the uncertainty instead of claiming a size ranking.

## Apply and verify

1. Read the actual catalogue, explicit visibility choices and the app's current catalogue-loading code before editing. Use the existing ordering mechanism; this preference does not request a new automatic sorter.
2. Apply the smallest order-only change. Verify that the set of model IDs, per-model metadata, visibility choices and unrelated settings are unchanged.
3. Check the running app's refreshed order through existing readback. A saved file alone is not proof the running bar adopted it. Distinguish source/default changes, this machine's saved order and actual running-app evidence. Do not restart Codex, change the selected chat model or operate Voice merely to test order.

## User preferences

Read [user-preferences.md](user-preferences.md) only when an open choice or a question about an earlier decision needs private preference evidence. Settled work needs no history lookup.

## Weekly public updates

On first use in a task, or the next use after a week in a long task, follow [public updates](references/public-updates.md). Respect opt-outs and permissions, preserve local edits, and never force/reset/discard or write plugin caches. Ask before installing an available update and explain the change afterward. Checking is not permission to install; updating the skill never authorizes its domain actions.
