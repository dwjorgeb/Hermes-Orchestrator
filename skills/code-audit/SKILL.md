---
name: code-audit
description: >
  Read-only code and security audit of a repo, branch, or subdirectory by ALL
  coding agents. Use when the user asks to audit, review, or security-check a
  repo (or part of it) WITHOUT implementing anything. Hermes clones the repo
  fresh to a temp dir, runs Claude Code (Fable), OpenCode (Kimi) and Codex as
  independent auditors, pitches them against each other until findings reach
  consensus, judges severity, writes a full report, then deletes the clone.
---

# Code Audit — three-agent read-only code & security review

You (Hermes) orchestrate and judge. **Fable** = Claude Code (`claude`),
**Kimi** = OpenCode (`opencode`), **Codex** = OpenAI Codex (`codex`).

This skill is **strictly read-only**. No agent may modify, fix, or refactor
anything — findings and fixes go in the report, not in the code.

## Phase 1 — Scope and fresh clone

Pin down the scope with the user if unclear:

- **Repo** — which one (usually a checkout under `/projects/<repo>`)
- **Range** — whole tree, a subdirectory, a branch, or a diff
  (`main...feat/x`, a commit range)
- **Focus** — general code quality + security, or a specific concern
  (auth, injection, secrets, crypto, a subsystem)

Clone fresh so every audit starts clean and no agent touches a working
checkout:

```bash
slug=<repo>-<scope>-$(date +%Y%m%d-%H%M)
git clone --quiet /projects/<repo> /tmp/audit-$slug
cd /tmp/audit-$slug && git checkout <branch>   # if auditing a branch
```

## Phase 2 — Independent audits

Launch all three agents **independently** (none sees the others' output) on
the clone. Audits run long — use the tmux pattern (as in code-build phase 3),
one session per agent, and poll each:

> "Perform a thorough code and security audit of <scope> in this repo. Assume
> vulnerabilities exist until proven otherwise — run whatever read-only tests,
> linters, or workflows help you confirm a suspicion. Hunt for: security
> issues (injection, authn/authz flaws, secrets in code, unsafe
> deserialization, path traversal, SSRF, XSS, weak crypto, dependency risks),
> correctness bugs, error-handling gaps, race conditions, and dangerous
> misconfigurations. You MUST NOT modify any file — this is a read-only audit.
> Report each finding as: title, severity (critical/high/medium/low/info) with
> one-line justification, file:line, evidence (code snippet or repro), and a
> concrete fix or mitigation."

Command recipes (all with `workdir=/tmp/audit-$slug`):

```bash
claude -p '<prompt>' --output-format text           # Fable
opencode run '<prompt>'                             # Kimi
codex exec --sandbox read-only '<prompt>'           # Codex
```

Follow-ups in each agent's own session: `claude -p --continue`,
`opencode run --continue`, `codex exec resume --last`.

## Phase 3 — Cross-examination to consensus

Merge the three raw reports, dedupe overlaps, then pitch the agents against
each other on the contested or high-stakes findings:

- Send each disputed finding to the agent(s) that did **not** raise it:
  > "Another auditor claims: <finding + evidence>. Verify it against the code.
  > Confirm with your own evidence, refute it, or adjust the severity —
  > and say why."
- Send refutations back to the original raiser for rebuttal, at most **2
  rounds** per finding.
- You judge the outcome: findings confirmed by 2+ agents stand as-is;
  single-agent findings that survive cross-examination stand with a note;
  anything still unresolved after 2 rounds goes in the report marked
  **disputed**, with each side's argument — and to the user if it's
  critical/high.
- You assign the final severity for every finding, with one line of rationale.
  Downgrade fearlessly when the evidence is thin.

## Phase 4 — Report

Write the full report to `/opt/data/audits/<YYYY-MM-DD>-<repo>-<scope>.md`
(persistent volume) — and if the source was a `/projects` checkout, also copy
it to `/projects/<repo>/.harness/audits/`:

- **Scope & method** — repo, branch/range, commit hash audited, date, auditors
- **Summary** — counts by severity, overall assessment in a few sentences
- **Findings** — one section each: severity (final, + who raised it), location,
  evidence, impact, and concrete fix/mitigation steps
- **Disputed** — unresolved findings with both sides' arguments
- **Clean bill areas** — what was examined and found solid
- **Recommended order of work** — what to fix first and why

Then render the report to PDF and deliver it:

```bash
pandoc /opt/data/audits/<report>.md --standalone \
  --metadata title='Code Audit — <repo> (<scope>)' \
  -o /opt/data/audits/<report>.pdf --pdf-engine=weasyprint
```

Send the PDF to the user — as a Telegram document when the conversation is on
Telegram, otherwise point them at the path. Both `.md` and `.pdf` live on the
`/opt/data` volume, so they're also on the host at `data/<name>/audits/`.

Give the user the summary and report path in chat.

## Phase 5 — Cleanup

Delete the clone so the next audit starts fresh:

```bash
rm -rf /tmp/audit-$slug
```

Do this even if the audit was aborted partway.
