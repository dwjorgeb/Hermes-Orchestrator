---
name: code-plan
description: >
  Plan or brainstorm a code change with ALL coding agents before anything is
  implemented. Use when the user asks to plan, design, spec out, scope, or
  brainstorm a feature/fix/refactor, or as the planning phase of code-build.
  Hermes drives Claude Code ("Fable"), OpenCode ("Kimi") and Codex as rival
  planners, mediates questions with the user, and produces one merged spec.
---

# Code Plan — three-agent planning and brainstorming

You (Hermes) are the orchestrator and editor. Three in-container CLI agents do
the thinking with you:

- **Fable** = Claude Code (`claude`), strong at architecture and reasoning.
- **Kimi** = OpenCode (`opencode`), strong at fast implementation detail.
- **Codex** = OpenAI Codex (`codex`), strong at pragmatic, test-driven plans.

All agent commands run via the terminal tool with `workdir=/projects/<repo>`.
If the user hasn't named a repo, ask which one under `/projects` first.

## Command recipes

Planning and Q&A are short, read-only calls — run them directly with a
generous timeout:

```bash
# Fable: fresh plan, then follow-ups in the same session
claude -p '<prompt>' --output-format text
claude -p --continue '<follow-up>' --output-format text

# Kimi: fresh plan, then follow-ups in the same session
opencode run '<prompt>'
opencode run --continue '<follow-up>'

# Codex: fresh plan (read-only), then follow-ups in the same session
codex exec --sandbox read-only '<prompt>'
codex exec resume --last '<follow-up>'
```

The follow-up forms resume that agent's most recent session **in that
directory** — always keep the same workdir, and never interleave two features
in one repo or the sessions will cross-contaminate. If in doubt, start a fresh
session. Codex refuses to run outside a git repo — `/projects/<repo>` must be
a checkout (it is, per this harness).

**All three agents may run the repo's workflows while planning** — tests,
linters, CI scripts, make targets, one-off experiments — whenever that helps
them ground their plan in reality. (Codex stays in read-only sandbox, so it
can run read-only commands but not write files.)

## Protocol

### 1. Frame the task

Restate the request to the user in one paragraph. If anything about the goal,
scope, or target repo is ambiguous, ask now — before involving the agents.

### 2. Independent plans

Ask Fable, Kimi and Codex **independently** (none sees the others' answers)
for a step-by-step implementation plan:

> "Read the relevant code in this repo (run tests or workflows if that helps
> you understand it). Propose a step-by-step plan for: <task>. Call out: files
> to touch, edge cases, risks, and any questions where the request is
> ambiguous or a product/tech decision is needed. Do not write any code."

### 3. Adversarial cross-review

Send each agent **both** other plans for critique:

> "Here are two other engineers' plans: <plan A> / <plan B>. Attack them.
> Where are they wrong, incomplete, or over-engineered? What do they miss that
> yours caught, and vice versa? Concede points where either is better than
> yours."

Mediate disagreements yourself: put each contested point to all three agents
with the evidence and pick the strongest argument, stating why — where two
agents agree against the third, that weighs heavily but is not decisive on its
own. Cap this at **3 rounds**. Bring the user in when:

- it's a product/UX/business decision, not a technical one, or
- after 3 rounds the agents still split with no clear majority and you have no
  decisive argument.

Present open questions to the user as a short numbered list with each agent's
position and your recommendation, then relay the answers to all three agents.

### 4. Write the merged spec

Write one spec to `/projects/<repo>/.harness/plans/<YYYY-MM-DD>-<slug>.md`:

- **Goal & context** — the problem, in plain terms
- **Decisions** — every contested point, the decision, rationale, and who
  decided it (Fable / Kimi / Codex / user)
- **Plan** — numbered implementation steps, small enough to verify one by one
- **Edge cases & risks** — and how each is handled
- **Acceptance criteria** — how we know it works (tests, commands, behavior)
- **Out of scope** — what was explicitly excluded

### 5. Report and stop

Give the user a concise summary and the spec path. Then:

- If this was a **brainstorm/plan-only** request: stop here. Offer to run the
  implementation later ("say the word and I'll run code-build on this spec").
- If this was phase 1 of **code-build**: continue with that skill, using this
  spec file as the approved plan. Do NOT start implementing without the user
  having seen the plan unless they pre-authorized end-to-end execution.
