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
- For example, **Terra → Sol → Astra** follows the catalogue's efficient, general-purpose and most-capable classes. A newer Sol still precedes an older Astra.
- Preserve explicit show/hide choices. Reordering alone never reveals, removes, replaces or selects a model. Preserve each model's routing and settings.
- For a new family or genuinely unknown relative class, inspect the current catalogue and authoritative provider material. If the class remains unknown, preserve its existing relative placement and report the uncertainty instead of claiming a size ranking.

## Apply and verify

1. User-requested — 2026-12-11: grouping should be automatic. On first load, restart and refresh, put new versions with their family even if their exact ID is missing from the release profile. Use the class order in `Resources/model-defaults.json`. Check a previously saved catalogue with a new GPT model stranded after Gemini.
2. Check the actual catalogue and visibility choices. Keep every model and its metadata. Only replace a button when asked, using visibility so older chats still work. A request to replace one generation does not authorize automatically hiding other versions.
3. Check the running app's refreshed order through existing readback. A saved file alone is not proof the running bar adopted it. Distinguish source/default changes, this machine's saved order and actual running-app evidence. Do not restart Codex, change the selected chat model or operate Voice merely to test order.

## User preferences

Read [user-preferences.md](user-preferences.md) only when an open choice or a question about an earlier decision needs private preference evidence. Settled work needs no history lookup.

## Weekly public updates

On first use in a task, or the next use after a week in a long task, follow [public updates](references/public-updates.md). Respect opt-outs and permissions, preserve local edits, and never force/reset/discard or write plugin caches. Ask before installing an available update and explain the change afterward. Checking is not permission to install; updating the skill never authorizes its domain actions.
