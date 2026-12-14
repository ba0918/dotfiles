# Optional review seats (kotowari-review / ba0918-review)

Seats for models from other providers, added alongside the quality reviewer in a full review by
kotowari-review or ba0918-review.

## Default

Every full review runs two seats, both from providers other than the one behind the main
session, so that the review crosses models. With the required seats, that makes four reviewers.

| Main session | Seats |
|---|---|
| Claude Code | gpt, neon |
| OpenCode, Codex, DSH | claude, neon |

Run fewer only when the person says so for this run; a count without names takes the seats in
the order of the row above.

## Seats

Each seat runs through the agentic-connector MCP `delegate` tool (read the `agentic-connector`
skill first). The registration name in each entry is the exact `name` to pass to `delegate`;
the seat label is only how the person refers to the seat and is never a registration name.

| Seat label | Registration name | Agent | Model |
|---|---|---|---|
| gpt | `opencode-astra` | OpenCode | `openai/gpt-6.3-astra` |
| neon | `agy-neon` | Antigravity CLI (`agy`) | `gemini-4-neon` |
| claude | `claude` | Claude Code (ACP adapter) | `opus` |

Pass these values for every seat:

- name: the registration name from the table
- profile: `review`
- cwd: the repository under review
- prompt: the review request itself, asking for no edits and for the findings as JSON

Reading the result: check `status` and `model_check`, then read the reply as the findings JSON.

When `delegate` reports an unknown name, call the `agents` tool once and compare its names with the
table. Report the seat as absent with that list; do not substitute another registration. The
registrations come from `ai/agentic-connector/seats.json` in the dotfiles repository.
