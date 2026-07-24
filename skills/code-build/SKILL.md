---
name: code-build
description: >
  End-to-end feature harness: plan with all coding agents, implement on a new
  branch with OpenCode (Kimi), adversarial review by Kimi, Claude Code (Fable)
  and Codex, fix loop, then push and open an MR. Use when the user asks to
  implement, build, or ship a feature/fix end-to-end, or to continue from a
  spec written by code-plan.
---

# Code Build — plan, implement, review, ship

You (Hermes) orchestrate. **Fable** = Claude Code (`claude`), **Kimi** =
OpenCode (`opencode`), **Codex** = OpenAI Codex (`codex`). Everything runs via
the terminal tool with `workdir=/projects/<repo>`. Kimi writes the code; all
three agents review it; you make every judgment call and escalate to the user
when stuck.

## Phase 1 — Plan

If the user points at an existing approved spec in `.harness/plans/`, use it.
Otherwise run the **code-plan** protocol first (read
`/opt/data/skills/code-plan/SKILL.md`) and confirm the plan with the user
unless they pre-authorized end-to-end execution.

## Phase 2 — Branch

```bash
git -C /projects/<repo> checkout <default-branch>
git -C /projects/<repo> pull
git -C /projects/<repo> checkout -b feat/<slug>
```

## Phase 3 — Implement (Kimi)

Implementation runs long — use a tmux session and poll it, the same PTY
pattern the bundled claude-code/codex skills use, never a bare blocking call:

```bash
tmux new-session -d -s kimi-impl -x 220 -y 50 \
  "cd /projects/<repo> && opencode run 'Implement the plan in .harness/plans/<file>.md, step by step. Keep changes scoped to the plan. Run the relevant tests, linters, and any repo workflows (CI scripts, make targets) before finishing. If the plan is ambiguous or you hit a decision point, STOP and print QUESTION: <what you need> instead of guessing.'; echo EXIT:$?"
tmux capture-pane -pt kimi-impl -S -200   # poll until EXIT: appears
```

- Kimi is free to run tests, linters, and repo workflows — require it to leave
  them green or explain exactly why not.
- If Kimi prints `QUESTION:` or you judge it stuck: discuss the point with the
  full council — you, Fable (`claude -p`), Codex
  (`codex exec --sandbox read-only`) and Kimi (`opencode run --continue`). If
  you can't reach a decision with clear consensus, bring in the user with each
  side's position and your recommendation. Relay the verdict to Kimi with
  `opencode run --continue 'Decision: ...'`.
- When done, verify yourself: `git status`, `git diff --stat`, run the test
  suite once more.

## Phase 4 — Adversarial review (all three agents)

Ask Fable, Kimi and Codex **independently** for a thorough review of the
branch diff. They may run tests, linters, and repo workflows to check their
suspicions before reporting (Codex runs read-only):

> "Review `git diff <default-branch>...HEAD` adversarially. Assume it's wrong
> until proven otherwise — run whatever tests, linters, or workflows you need
> to confirm or kill each suspicion. Hunt for: correctness bugs, broken edge
> cases vs the spec at <plan-file>, security issues, regressions, missing
> tests, and plan steps that were skipped or half-done. Report findings as a
> numbered list, each with severity (blocker/major/minor/nit), file:line, and
> a concrete fix. No style nitpicks beyond nits. If clean, say so explicitly."

Collect all three reviews. You are the judge: dedupe overlapping findings,
throw out false positives (say why), and rank what remains. Findings raised by
two or more agents are almost always real. When agents split on whether
something is a real issue, put it to them head-to-head once; if still split,
apply the fix anyway when it's cheap, else ask the user.

## Phase 5 — Fix loop

If any blocker/major findings survive:

1. Hand Kimi the consolidated findings:
   `opencode run --continue 'Code review findings, fix each one: <list>'`
   (tmux, as in phase 3)
2. Re-run phase 4 on the updated diff.
3. Repeat at most **3 loops**. Still not clean? Stop and give the user the
   remaining findings, what was tried, and a recommendation — let them decide.

## Phase 6 — Push and open the MR

```bash
git -C /projects/<repo> push -u origin feat/<slug> \
  -o merge_request.create \
  -o merge_request.title='<title>' \
  -o merge_request.description='<summary>'
```

(GitLab push options; if the repo's remote is GitHub, use `gh pr create`
instead.) The MR description carries: what was built (from the spec), key
decisions, review outcome (findings raised and fixed, per agent), and test
status.

## Report

Finish with a concise summary for the user: spec path, branch, MR link, what
each agent contributed, review findings and how they were resolved, and
anything you had to escalate.
