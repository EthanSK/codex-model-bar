# Exact-call Voice setup

Model Bar 1.3.0 / build 62 adds `--voice-setup-v1`. The running signed bar owns the native controls; a second CLI process forwards one JSON request from stdin and prints one JSON receipt. The older `--voice-speed-v1` remains compatible and independent.

H Chat owns new-call detection, exact thread navigation, unique-title validation and cancellation when physical input occurs after launch. Model Bar independently validates the active H Chat call through its public `voice.identity` command, Codex PID, unique visible window title, exact conversation pane, unchanged draft, current focus and physical input before using the existing native model, reasoning and speed controls. Missing or ambiguous evidence refuses. Neither endpoint starts a call, creates a draft/window or runs a model turn.

## Request

```json
{
  "requestId": "00000000-0000-4000-8000-000000000001",
  "callToken": "00000000-0000-4000-8000-000000000002:00000000-0000-4000-8000-000000000003:123",
  "expiresAtMs": 1796055000000,
  "chatTitle": "Exact Voice chat title",
  "phase": "apply",
  "modelPolicy": "latest-supported-sol",
  "speed": "preserve",
  "expectedModel": "gpt-6.1-sol",
  "expectedReasoning": "xhigh",
  "expectedSpeed": "fast"
}
```

- `phase`: `inspect`, `apply` or `verify`.
- `modelPolicy`: `preserve`, `configured` or `latest-supported-sol`. Latest Sol is resolved from the bar's native catalogue: visible numeric GPT Sol generations, newest first. No hardcoded generation fallback.
- From build 86, `configured` takes a unique visible catalogue ID in `targetModel` and a supported `targetReasoning`. It requires `speed: preserve` and reports the resulting tier, even if switching models reset it. Only the Voice agent can use the thread-scoped speed setter. The other policies reject these extra fields.
- `speed`: `preserve`, `standard`, `fast` or `ultrafast`.
- `expectedModel`, `expectedReasoning`, `expectedSpeed`: optional only on inspection; all three are required on apply/verify. They must exactly match the native canonical before-state. Preserved speed means that inspected speed, even if selecting a model changes its tier.
- `callToken`: exact `THREAD_UUID:CALL_UUID:PID`; PID must be positive.
- `expiresAtMs`: one immutable Unix-millisecond deadline across phases, at most 30 seconds away. Every phase gets a fresh request ID; never renew the deadline or replay an uncertain apply.
- Maximum input: 4,096 bytes. Invalid enum values do not execute. Accepted request IDs cannot be replayed before expiry.

## Sequence and receipt

1. Inspect returns canonical `beforeModel`, `beforeReasoning`, `beforeSpeed`, the same observed after-state, visible `displaySpeed`, and `resolvedModel`, with `result: inspected`. No model/reasoning/tier is selected.
2. Apply receives that exact baseline. Unsupported reasoning/tier refuses before changing models. It selects the resolved model at most once, preserves the original reasoning with existing directional controls where necessary, and explicitly selects the requested/preserved native tier at most once. It returns `applied` or `already-selected` only after native and visible bar readback agree.
3. Verify receives the confirmed after-state as its expected baseline. It reads only and returns `verified`; it never repairs a mismatch.

Every receipt echoes `requestId`, `callToken`, `expiresAtMs` and `phase`. Observations are optional on `refused`. An uncertain native action clears unknown after-fields instead of presenting the pre-action state as a current readback. `reason` is a bounded internal diagnostic code; failed/uncertain apply is terminal, without replay or automatic rollback.

From build 63, identity refusals distinguish `call-identity-unknown`, `call-identity-unavailable`, `call-inactive`, and `call-changed`. Only a correlated, confirmed active valid different token produces `call-changed`. None permits a selection. The legacy speed-only strict boolean identity check remains compatible. These reasons do not replace the exact-pane or duplicate-title guards.

From build 82, native inspection also preserves the Speed-menu reader's refusal (`speed-menu-unavailable`, `speed-selection-unreadable`, or `speed-menu-cleanup-unconfirmed`). An unreadable model, unavailable post-menu model read, or changed model/reasoning has its own `native-*` reason. These remain strict refusals: they neither prove that the call changed nor permit another selection attempt. Older installed bars can return the less specific `call-or-composer-unavailable` for these cases; that historical receipt cannot identify which native read failed.

From build 83, the native reader recognises both `Speed {tier}` submenus and Codex's two-choice Fast-mode toggle. The toggle's exact action label is inverted to read its displayed state: `Enable fast mode` means Standard; `Enable standard mode` means Fast. Inspection and same-tier verification never press that toggle. A different requested tier on the toggle surface still refuses; directional selection requires the existing Speed submenu. Multiple matching rows, including mixed surfaces, remain unreadable. This source/fixture compatibility coverage does not establish which AX rows a particular failed live request exposed.

Successful receipts include `beforeModel`, `beforeReasoning`, `beforeSpeed`, `afterModel`, `afterReasoning`, `selectedSpeed`, `displaySpeed`, and `resolvedModel`. Reasoning must remain identical across all phases. `effectiveFirstTurn` is always `unverified`: selecting a model applies to subsequent turns and does not establish what answered the opening Voice turn.

Codex's normal native speed setter can also remember that tier for future chats. `nativeSpeedDefaultMayChange` is true when a native speed choice was attempted, or an apply transport outcome is unknown. This route does not borrow an empty draft, create a window, prepare/restore defaults or proactively write a global model configuration.

The relay logs correlated request ID, phase, result and internal reason to the normal Model Bar diagnostic log, without chat title, draft or speech content. Inert tests use injected controls and disposable local ports; they do not establish physical Voice-call acceptance.
