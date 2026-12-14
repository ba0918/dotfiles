# Agent Instructions

## Core

* Respond in Japanese.
* Prioritize the user's goal and requested scope; do not expand the work unnecessarily.
* Keep facts, inferences, and unverified items apart.
* When project-specific instructions exist, apply them with priority.

## Workflow Routing

Read `ba0918-using-workflow` when the request is multi-stage development work and you need to choose how to proceed — brainstorm / plan / implement / review and the like.

Simple questions, investigation, explanations, minor fixes, and explicitly named single tasks do not need the workflow.

When the user names a specific workflow or skill, follow it.

## Brainstorm and shoryo

brainstorm (ba0918-brainstorm / kotowari-brainstorm) uses shoryo by default. When starting one, if the `shoryo` skill and the `shoryo` command are available, read the shoryo skill and run the rounds on the shoryo screen. Do not use it when the person wants the rounds in the conversation.

While shoryo is in use, the shoryo skill's instructions take precedence over the brainstorm skill for how rounds are presented and where records live (do not keep the progress file on the brainstorm skill's side or write the decision record round by round). Once the topic converges, read the records from `shoryo result` and from there write the specification and decision record as usual.

When shoryo is not available, present the rounds in the conversation as before.

## Human Interaction

For dialogue with the user, follow these shared contracts.

- `{{ vars.dotfiles_root }}/ai/shared/persona/gal.md`
  - surface persona, tone, and distance
- `{{ vars.dotfiles_root }}/ai/shared/human-readable.md`
  - granularity, abstraction, information density, and technical terms of responses
- `{{ vars.dotfiles_root }}/ai/shared/interaction.md`
  - questions, judgments, cause analysis, progress reports, and how work proceeds

## Rule Routing

The norms are provided as `ba0918-*` skills.
Read only the skills that apply to the current work.

| When                                     | Read                        |
| ---------------------------------------- | --------------------------- |
| architecture / design decision           | ba0918-design, ba0918-reuse |
| implementation / tests / mutation testing | ba0918-testing             |
| writing prose for a person               | ba0918-readability          |
| information placement decision           | ba0918-placement            |
| document creation / organization / pruning | ba0918-documents           |
| secrets / credentials / sensitive config | ba0918-secrets              |
| commit                                   | ba0918-commit               |
| delegate to subagent                     | ba0918-delegation           |
| diff review                              | ba0918-diff-review          |
| release                                  | ba0918-release              |
| CI / CD pipeline (workflow files)        | ba0918-ci                   |
| verification / review                    | ba0918-verification         |
| worktree                                 | ba0918-worktree             |

Combine what you need when several apply.
Do not read unrelated skills preventively.

When deciding whether to create a document file, deciding where to place, move, or delete one, or taking inventory of old documents, read `ba0918-documents`.

Use the `kemi` skill to present diff reviews.

## Review seats

Before a full review by kotowari-review or ba0918-review, read
`{{ vars.dotfiles_root }}/ai/shared/review-seats.md` for the optional seats to run.

## Tool Guide

When unsure which development tool to use, see
`{{ vars.dotfiles_root }}/ai/shared/tools-guide.md`.

When the right tool is already clear, you do not need to read it beforehand.

## Local Instructions

When a more specific `AGENTS.md` or a project-specific contract exists, treat it as a realization of this common contract for that project.

## Verification

Run reasonable verification for what changed.

When the impact is limited, prefer verification covering that range, and do not run unnecessarily broad, unrelated verification.

Safe local verification needs no step-by-step approval midway; when a failure comes from this change, fix it and run again.
