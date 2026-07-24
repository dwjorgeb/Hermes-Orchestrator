# Hermes Agent — Docker Compose

Run **one or many** [Hermes Agent](https://hermes-agent.nousresearch.com/docs/user-guide/docker)
instances on a single host. Every instance is a fully isolated Docker Compose
project (`hermes-<name>`) with its own container, ports, and persistent data
directory — so you can run a `default` agent, a `research` agent, and a
`coder` agent side by side without them touching each other.

```
.
├── docker-compose.yml        # one parameterized service, reused per instance
├── hermesctl                 # helper CLI to manage instances
├── Dockerfile                # derived image: Hermes + Claude Code + Codex + gbrain
├── instances/
│   ├── default.env           # orchestration config for the "default" instance
│   └── default.runtime.env.example   # template for API keys / dashboard / API server
├── data/                     # <created on first run> per-instance /opt/data (gitignored)
│   └── default/
└── projects/                 # <created on first run> repos for Claude Code (gitignored)
```

> **Instances vs. profiles.** This project runs each agent as a **separate
> container** (instance). Hermes also has built-in *profiles* — multiple agents
> inside one container/gateway. Use profiles for lightweight personas that share
> a runtime (`./hermesctl exec default hermes profile create coder`); use
> instances when you want hard isolation, separate resource limits, or separate
> ports.

## Prerequisites

- Docker Engine + Docker Compose **v2** (`docker compose version`).
- An API key for your model provider (e.g. Anthropic or OpenAI), **or** a
  local/self-hosted OpenAI-compatible endpoint (see [Local models](#local-models)).

## Quick start (single instance)

```bash
# 1. First-time setup — interactive wizard writes config + keys into ./data/default
./hermesctl setup default

# 2. Start the gateway (detached)
./hermesctl up default

# 3. Check it
./hermesctl ls
./hermesctl logs default
```

The gateway is now running; chat platforms configured during `setup` work right
away. The OpenAI-compatible API on `http://127.0.0.1:8642` is **opt-in** —
enable it in `instances/default.runtime.env` (see
[Secrets & runtime options](#secrets--runtime-options)). To attach an
interactive Hermes shell:

```bash
./hermesctl shell default
```

## Running multiple instances

```bash
# Scaffold a second instance — ports are auto-assigned (8643 / 9120, …)
./hermesctl new research

# Configure + start it
./hermesctl setup research
./hermesctl up research

# Manage the whole fleet at once
./hermesctl ls
./hermesctl all up
./hermesctl all upgrade
```

Each `./hermesctl new <name>` creates `instances/<name>.env` with the next free
port pair and a matching `data/<name>/` directory. Edit that `.env` to change
ports, resource limits, or the data location.

To enable the dashboard or the OpenAI-compatible API server on the new instance,
copy the runtime template `new` dropped alongside it, then restart:

```bash
cp instances/<name>.runtime.env.example instances/<name>.runtime.env
# edit it, then:
./hermesctl restart <name>
```

## Configuration

Each instance has up to two files in `instances/`:

| File | Committed? | Purpose |
|------|-----------|---------|
| `<name>.env`              | yes | Orchestration: image, ports, bind host, data dir, limits. Used for compose interpolation only — **never** injected into the container. |
| `<name>.runtime.env`      | no (gitignored) | Runtime config + secrets: API keys, dashboard auth, API server. Auto-created empty by hermesctl and injected into the container (empty = nothing injected). |

### Secrets & runtime options

API keys can live in either place; pick one:

1. **The setup wizard** (`./hermesctl setup <name>`) stores them in
   `data/<name>/.env` inside the agent's own data dir. Simplest path.
2. **`instances/<name>.runtime.env`** to override or manage them as deploy
   config. Copy the template and uncomment what you need:

   ```bash
   cp instances/default.runtime.env.example instances/default.runtime.env
   # edit instances/default.runtime.env, then:
   ./hermesctl restart default
   ```

   This file also enables the dashboard and the OpenAI-compatible API server
   (`API_SERVER_KEY` is required whenever the server is enabled — even on the
   default loopback bind). Leave keys **commented out** if unused — an empty
   value would shadow the key written by `setup`.

### Key `<name>.env` settings

| Variable | Default | Notes |
|----------|---------|-------|
| `HERMES_IMAGE` | `nousresearch/hermes-agent:latest` | Pin a tag for reproducible deploys. |
| `GATEWAY_PORT` | `8642` | Host port → container `8642` (OpenAI-compatible API, opt-in). Unique per instance. |
| `DASHBOARD_PORT` | `9119` | Host port → container `9119` (web UI). Unique per instance. |
| `BIND_HOST` | `127.0.0.1` | Set `0.0.0.0` to expose on the LAN — secure auth first. |
| `HERMES_DATA_DIR` | `./data/<name>` | Bind-mounted to `/opt/data`. |
| `MEM_LIMIT` / `CPU_LIMIT` | `12G` / `5.0` | Per-instance caps (tuned for 8c/32G; `new` scaffolds a conservative `4G`/`2.0`). MEM is a hard OOM ceiling; CPU is a throttle. See the sizing note in `default.env`. |
| `SHM_SIZE` | `1g` | Shared memory for headless browser tools. |
| `RESTART_POLICY` | `unless-stopped` | Standard Docker restart policy. |

## Dashboard

Enable the web UI by setting `HERMES_DASHBOARD=1` **and** the basic-auth creds
in `instances/<name>.runtime.env`, then `./hermesctl restart <name>`. The creds
are not optional: the in-container bind is non-loopback, so without them (or
`HERMES_DASHBOARD_INSECURE=1`) the dashboard fails closed at startup. It is
served on the mapped `DASHBOARD_PORT` (e.g. `http://127.0.0.1:9119`).

## Hermes's model (the brain)

The model Hermes **thinks with** — every message, every tool-call loop — is its
`main` model, set per instance. The easiest path is the interactive wizard,
which writes the model choice to `data/<name>/config.yaml` and any API keys to
`data/<name>/.env`:

```bash
./hermesctl setup default                    # full first-run wizard (incl. model)
./hermesctl exec default hermes model        # change the model later
```

Or configure it as deploy config: put the provider's key in
`instances/<name>.runtime.env` (e.g. `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`,
`OPENROUTER_API_KEY`) and set the `model:` block in `data/<name>/config.yaml`:

```yaml
model:
  provider: anthropic          # see provider list below
  default: claude-opus-4-7     # the model id ("model:" also works as this key)
  base_url: ""                 # set only for a custom OpenAI-compatible endpoint
  api_mode: ""                 # chat_completions | codex_responses | anthropic_messages
                               # (empty = auto-detect from the URL)
```

Reasoning depth is a **separate** `agent:` key, not part of `model:`:
`agent.reasoning_effort` accepts `none|minimal|low|medium|high|xhigh` (default
`medium`).

**Providers** (string → auth env var), non-exhaustive — run `hermes model` for
the live list: `anthropic` (aliases `claude`/`claude-code`; `ANTHROPIC_API_KEY`),
`openai-api` (direct OpenAI; `OPENAI_API_KEY`, optional `OPENAI_BASE_URL`),
`openrouter` (`OPENROUTER_API_KEY`), `nous`, `gemini`, `deepseek`, `xai`,
`copilot`, `azure-foundry`, `bedrock`, `ollama-cloud`, `lmstudio`, and `custom`
for any self-hosted OpenAI-compatible server (vLLM, local Ollama, llama.cpp —
set `provider: custom` + `base_url`; see [Local models](#local-models-vllm-ollama-etc)).
Switch models mid-session with the `/model` slash command.

> **Can I use Codex as the brain?** Yes — two ways. `provider: openai-api` with
> `OPENAI_API_KEY` and a `gpt-*` model id (ids are free-form, no whitelist), or
> `provider: openai-codex` which uses **ChatGPT-subscription** auth via
> device-code OAuth — run `./hermesctl exec <name> hermes auth add openai-codex`
> once (credentials persist in `/opt/data`). The latter uses `api_mode:
> codex_responses`.

## Coding agents (Claude Code, Codex, OpenCode)

Hermes can drive **Claude Code**, **OpenAI Codex** and **OpenCode** as
autonomous coding agents. An architecture constraint shapes how:

> **The coding agents run *inside* the Hermes container, not as separate
> services.** Hermes has no ACP (Agent Client Protocol) *client* for them yet —
> its ACP support is server-side only (for editors like Zed connecting **to**
> Hermes), and ACP's only stable transport is stdio (the client spawns the
> agent as a subprocess), so a sidecar container exposes no endpoint to connect
> to. The supported integration today is Hermes' bundled
> [`claude-code`](https://hermes-agent.nousresearch.com/docs/user-guide/skills/bundled/autonomous-ai-agents/autonomous-ai-agents-claude-code)
> and `codex` skills, which run the CLIs in-container (`claude -p '<task>'`,
> `codex exec '<task>'`, `opencode run '<task>'`) via Hermes' terminal tool. So
> we ship a **derived image** with the CLIs installed rather than extra compose
> services.

### Setup

```bash
# 1. Build the Hermes + coding-agents image (hermes-coding:latest)
./hermesctl build

# 2. Point an instance at it
#    edit instances/<name>.env:  HERMES_IMAGE=hermes-coding:latest

# 3. Add auth in instances/<name>.runtime.env (copy from the .example), then:
./hermesctl restart <name>
```

`./hermesctl upgrade <name>` and `./hermesctl pull <name>` automatically
**rebuild** this image (instead of pulling) for any instance whose
`HERMES_IMAGE` is `hermes-coding:latest`.

### Auth

In `instances/<name>.runtime.env`:

> **⚠️ Prefix coding-agent keys with `_HERMES_FORCE_`.** Hermes hard-blocklists
> provider credentials (`CLAUDE_CODE_OAUTH_TOKEN`, `ANTHROPIC_API_KEY`,
> `OPENAI_API_KEY`, …) and strips them from the environment it hands to the CLIs
> it spawns (`tools/environments/local.py`), as a security hardening
> ([GHSA-rhgp-j443-p4rf](https://github.com/NousResearch/hermes-agent/security/advisories)).
> `terminal.env_passthrough` **cannot** re-allow them — it deliberately refuses
> blocklisted vars. Without the workaround, `claude`/`codex` report "Not logged
> in" even though the key is set. The intended escape hatch is the
> **`_HERMES_FORCE_` prefix**: a var named `_HERMES_FORCE_<NAME>` is injected
> into terminal subprocesses as `<NAME>`. So set them in `runtime.env` as:

| Agent | Subscription billing | API billing |
|-------|----------------------|-------------|
| Claude Code | `_HERMES_FORCE_CLAUDE_CODE_OAUTH_TOKEN` — value from `claude setup-token` on your workstation (browser, ~1-year token; Pro/Max/Team/Enterprise) | `_HERMES_FORCE_ANTHROPIC_API_KEY` |
| Codex | `_HERMES_FORCE_OPENAI_API_KEY` (or `./hermesctl exec <name> hermes auth add openai-codex` for device-code OAuth stored in `/opt/data`) | `_HERMES_FORCE_OPENAI_API_KEY` |
| OpenCode | whichever provider you configure — e.g. `_HERMES_FORCE_ANTHROPIC_API_KEY` or `_HERMES_FORCE_OPENAI_API_KEY` (config in `/opt/data/opencode` via `OPENCODE_CONFIG_DIR`) | same |

> Then `./hermesctl restart <name>` (runtime.env is container env — needs the
> recreate). Verify *through Hermes* (ask it to run `claude -p 'Reply: ok'`), not
> via `hermesctl exec` — a raw exec has the un-stripped container env and would
> mislead you. The plain (unprefixed) keys also work for the gateway's own use;
> only the *terminal-spawned CLIs* need the `_HERMES_FORCE_` form. (gbrain is an
> MCP server, a different code path — it gets `OPENAI_API_KEY` via an `env:`
> block on its `mcp_servers` entry; see [gbrain](#gbrain-knowledge-layer).)

> From **2026-06-15**, `claude -p` on subscription plans draws from a separate
> monthly Agent SDK credit pool. For multi-user/commercial use, API-key auth is
> the policy-clean path. Codex also **refuses to run outside a git repo** — keep
> each `/projects/<repo>` under version control.

### Projects

Repos live under `./projects/` on the host, bind-mounted to `/projects`
(`PROJECTS_DIR` in `<name>.env`). Hermes runs the agent with
`workdir=/projects/<repo>`, so put a checkout there and ask Hermes to work on
it. Shared across instances by default — point `PROJECTS_DIR` at a per-instance
path for isolation.

### One image, many projects?

**Yes.** There's no long-running "agent server" to share — each task is a fresh
`claude -p` / `codex exec` / `opencode run` invocation scoped to its `workdir`. One built image
serves every instance and every repo; Hermes just sets the working directory
per task. Concurrency is bounded by the Hermes instance's
`CPU_LIMIT`/`MEM_LIMIT`, not by the coding agent. Several Hermes instances can
share the same image and the same `./projects` tree.

> **About ACP:** if/when Hermes ships its generalized ACP client
> ([issue #5257](https://github.com/NousResearch/hermes-agent/issues/5257) —
> adds `claude-acp`/`codex-acp` providers, both unmerged today), the image
> already bundles the `claude-agent-acp` adapter, so switching is just an env
> var (`HERMES_ACP_CLAUDE_COMMAND`) and provider change. Don't build on it yet.

### Code harness (plan → implement → review → MR)

Two custom skills in `./skills/` turn Hermes into an orchestrator over Claude
Code ("Fable"), OpenCode ("Kimi") and Codex:

- **code-plan** — planning/brainstorming only. All three agents draft plans
  independently, attack each other's plans, Hermes mediates (bringing you in
  for open questions) and writes one merged spec to
  `/projects/<repo>/.harness/plans/<date>-<slug>.md`.
- **code-build** — full pipeline: code-plan → new `feat/<slug>` branch → Kimi
  implements (tests/workflows must stay green; doubts go to the full council,
  unresolved ones go to you) → adversarial review by **all three** agents →
  Kimi fixes, up to 3 loops → push + MR (GitLab push options, or
  `gh pr create` on GitHub).
- **code-audit** — read-only code & security audit of a repo, branch, or
  subdirectory. Hermes clones the repo fresh to `/tmp`, all three agents audit
  independently (no code changes allowed), contested findings are
  cross-examined between agents until consensus, and Hermes writes a severity-
  judged report to `/opt/data/audits/` (plus `.harness/audits/` in the repo),
  rendered to PDF (pandoc + weasyprint) and sent to you over Telegram, then
  deletes the clone.

All agents may run the repo's tests, linters, and workflows while planning and
reviewing, not just while implementing (Codex plans/reviews read-only).

Install into an instance (`data/` is gitignored, so copy — symlinks break
across the bind mount), then reload:

```bash
mkdir -p data/<name>/skills
cp -r skills/code-plan skills/code-build skills/code-audit data/<name>/skills/
# then in chat: /reload-skills
```

Trigger them naturally: "brainstorm X with the agents" runs code-plan only;
"implement X end to end" runs code-build. Requires the agents' auth to be
working (see Auth above — Kimi needs e.g. `_HERMES_FORCE_MOONSHOT_API_KEY`).

## gbrain (knowledge layer)

[gbrain](https://github.com/garrytan/gbrain) is a knowledge "brain" (hybrid-RAG
search + synthesis over a local store) that runs as an **MCP server**. It runs
as a **separate sidecar container per instance** in **HTTP** mode — one shared
process that Hermes, Claude Code, and Codex all hit concurrently.

> **Why a sidecar, not bundled?** In stdio mode each client *spawns its own*
> `gbrain serve`, and they all fight over the single embedded-Postgres (pglite)
> data dir — only one works at a time. One long-lived `gbrain serve --http`
> process holds the lock once and serves every client over `http://gbrain:3131`.

It reuses the `hermes-coding` image (which already has Bun + gbrain) with an
entrypoint override, so there's no second image to build.

**Embeddings** are set in `instances/<name>.runtime.env` (the sidecar reads it,
*not* Hermes' `/opt/data/.env`). You **must** set `GBRAIN_EMBEDDING_MODEL`
(provider-prefixed) — without it gbrain defaults to ZeroEntropy, not OpenAI. The
store pins the model + dimensions, so pick one before ingesting:

```bash
# A) reuse an OpenRouter key (OpenRouter added embeddings in late 2025; its
#    catalog includes openai/text-embedding-3-large). Its recipe caps at 1536d:
GBRAIN_EMBEDDING_MODEL=openrouter:openai/text-embedding-3-large
GBRAIN_EMBEDDING_DIMENSIONS=1536
OPENROUTER_API_KEY=sk-or-...

# B) direct OpenAI (native 3072d; separate OpenAI key):
GBRAIN_EMBEDDING_MODEL=openai:text-embedding-3-large
GBRAIN_EMBEDDING_DIMENSIONS=3072
OPENAI_API_KEY=sk-...
```

`ZEROENTROPY_API_KEY` / `VOYAGE_API_KEY` are also supported (their own models +
dims). The gbrain container isn't subject to Hermes' terminal blocklist, so plain
keys are fine here.

### Setup

```bash
# 1. enable the sidecar for this instance
#    edit instances/<name>.env:  GBRAIN_ENABLED=1
# 2. (re)create so the duo comes up
./hermesctl up <name>          # brings up hermes + gbrain (profile-gated)
# 3. wire it
./hermesctl gbrain-setup <name>
```

`gbrain-setup` (idempotent):

1. **Mints a static bearer token** with the sidecar briefly stopped (`gbrain auth
   create` needs the pglite lock the running server holds), saves it to
   `data/<name>/gbrain.token` (reused on re-run; delete to rotate).
2. **Starts the gbrain sidecar.** The sidecar's entrypoint clears stale pglite
   locks (`.gbrain-lock` dirs, `postmaster.pid`) on every start, so an unclean
   shutdown can't wedge it with "Timed out waiting for PGLite lock".
3. **Registers Claude Code** against `http://gbrain:3131/mcp` (HTTP transport,
   user scope, with the bearer header).
4. **Registers Codex** (stdio→HTTP `mcp-remote` bridge appended to
   `data/<name>/codex/config.toml`) and **OpenCode** (`mcp.gbrain` remote entry
   merged into `data/<name>/home/.config/opencode/opencode.json` — OpenCode's
   global config under the HOME Hermes gives terminal subprocesses).
5. **Prints the Hermes config** to apply (see below).

The store lives in its own dir (`data/<name>/gbrain/`, `GBRAIN_DATA_DIR`),
separate from `/opt/data`, and survives `restart`/`upgrade`. Agents see gbrain's
tools namespaced as `mcp_gbrain_*`.

### Connecting the four clients

All connect by **URL** with `Authorization: Bearer <token>` (the token from step 1):

- **Hermes** — add to `data/<name>/config.yaml`, then `/reload-mcp` (over
  Telegram) or `./hermesctl restart <name>`:

  ```yaml
  mcp_servers:
    gbrain:
      url: "http://gbrain:3131/mcp"
      headers:
        Authorization: "Bearer gbrain_…"
  ```
  (Do **not** also set `auth: oauth` — that's for the OAuth PKCE flow; the static
  bearer goes in `headers`.)
- **Claude Code** — done by `gbrain-setup`:
  `claude mcp add --transport http --scope user gbrain http://gbrain:3131/mcp --header "Authorization: Bearer gbrain_…"`
- **Codex** — done by `gbrain-setup`: a stdio→HTTP bridge in
  `data/<name>/codex/config.toml` (Codex's native HTTP-MCP support is
  version-dependent; the bridge works everywhere):

  ```toml
  [mcp_servers.gbrain]
  command = "npx"
  args = ["-y", "mcp-remote", "http://gbrain:3131/mcp", "--header", "Authorization: Bearer gbrain_…"]
  ```
- **OpenCode** — done by `gbrain-setup`: a remote MCP entry in its global
  config (`data/<name>/home/.config/opencode/opencode.json`):

  ```json
  "mcp": { "gbrain": { "type": "remote", "url": "http://gbrain:3131/mcp",
    "enabled": true, "headers": { "Authorization": "Bearer gbrain_…" } } }
  ```

### Notes

- **`--bind 0.0.0.0` is mandatory** for the sidecar (set in the compose service):
  gbrain defaults to `127.0.0.1`, which is unreachable cross-container.
- **Auth can't be turned off** — gbrain's `/mcp` always requires a bearer
  ([hardened](https://github.com/garrytan/gbrain)); the `gbrain auth create`
  token is non-expiring. The sidecar is also not published to the host (only on
  the compose network), so it's not externally exposed.
- The `gbrain.token` file is a plaintext credential under `data/` (gitignored).
  Rotate by deleting it and re-running `gbrain-setup`.
- **Verify the wiring** end-to-end with `./hermesctl gbrain-health <name>` — it
  probes `/health`, checks `/mcp` accepts the token (and rejects without it), and
  shows which of the four clients are registered.

### Migrating a bundled store to the sidecar

If you ran the old **bundled** (stdio) gbrain, its store is at `data/<name>/.gbrain`.
The sidecar reads from `data/<name>/gbrain/.gbrain` (`GBRAIN_DATA_DIR`). Move it
across with everything stopped (so you're not copying a live database):

```bash
./hermesctl down default                                  # stop the duo

mkdir -p data/default/gbrain
mv data/default/.gbrain data/default/gbrain/.gbrain        # relocate the store

# clear stale lock/pid from the previous shutdown so Postgres starts clean
rm -rf data/default/gbrain/.gbrain-lock 2>/dev/null
rm -f  data/default/gbrain/.gbrain/brain.pglite/postmaster.pid 2>/dev/null

chown -R "$(id -u):$(id -g)" data/default/gbrain           # sidecar runs as your uid

sed -i 's/^GBRAIN_ENABLED=.*/GBRAIN_ENABLED=1/' instances/default.env
./hermesctl up default
./hermesctl gbrain-setup default        # mints a fresh HTTP token IN the ported store
./hermesctl gbrain-health default
```

The store keeps its `config.json` (embedding model + dimensions), so your
existing vectors stay valid. For a **ported store, do NOT set
`GBRAIN_EMBEDDING_MODEL`/`GBRAIN_EMBEDDING_DIMENSIONS` in `runtime.env`** — the
store's `config.json` already pins them, and an env var would override it and
mismatch your vectors. Only set the API key (`OPENROUTER_API_KEY` /
`OPENAI_API_KEY`) the store's model needs. `gbrain-setup` skips `init` when a
store already exists (a newer gbrain's `init` can reject a valid older store —
e.g. OpenRouter at 3072, now capped at 1536 — but `serve` reads it fine) and
mints an HTTP token into it.

## Local models (vLLM, Ollama, etc.)

Point an instance at any OpenAI-compatible endpoint by editing its
`data/<name>/config.yaml` after setup:

```yaml
model:
  provider: custom
  model: my-model
  base_url: http://host.docker.internal:8000/v1   # or a service on a shared network
  api_key: "none"
```

To co-locate a vLLM server, add it to a `docker-compose.override.yml` (ignored
by git) on a shared network and reference it by service name. See the upstream
[Docker guide](https://hermes-agent.nousresearch.com/docs/user-guide/docker)
for a full vLLM example.

## Pushing to GitLab (git over SSH)

Hermes runs its git/ssh subprocesses (and the ones Claude Code / Codex spawn)
under **`HOME=/opt/data/home`** — the default profile's home, *not* `/opt/data`.
So a push key must live at **`/opt/data/home/.ssh/`** (host:
`data/<name>/home/.ssh/`), with the strict perms ssh demands or it silently
refuses the key. The helper does all of that:

```bash
./hermesctl git-key default            # or: git-key default <host>  (default gitlab.com)
```

It generates a passphrase-less `ed25519` key there (required for non-interactive
push), seeds `known_hosts` for the host, writes a default `.gitconfig`
identity, fixes perms/ownership, and prints the **public** key. Then:

1. Add that public key to GitLab as a **Deploy key with write access** (repo →
   Settings → Repository → Deploy keys → check *Grant write permissions*).
   A write deploy key is scoped to one repo and revocable — safer than your
   personal account key. *(Deploy **tokens** can't push; for an HTTPS
   alternative use a Project Access Token with the `write_repository` scope and
   a `https://oauth2:<token>@gitlab.com/...` remote.)*
2. In each repo under `/projects`, use the SSH remote:
   `git remote set-url origin git@gitlab.com:<group>/<repo>.git`
3. Test: `./hermesctl exec default sh -c 'HOME=/opt/data/home ssh -T git@gitlab.com'`

It's on the `/opt/data` volume, so it survives `restart`/`upgrade`. The key is a
plaintext private key on disk (gitignored via `data/`) — keep it a scoped,
revocable deploy key.

## Applying config changes (reload vs recreate)

Hermes config comes in two tiers with very different update paths — and most of
it can be applied **remotely from Telegram**, no SSH:

| Change | How to apply | Recreate / SSH? |
|--------|--------------|-----------------|
| `config.yaml` `model.context_length`, `compression.*` | takes effect on the next message | no |
| `config.yaml` model / provider / `api_mode`, tools | `/restart` (Telegram) or `docker exec hermes hermes gateway restart` | no |
| `/opt/data/.env` secrets / API keys | `/reload` (CLI) or `/restart` (Telegram) | no |
| MCP servers (`config.yaml`) | `/reload-mcp` (Telegram **or** CLI) | no |
| Skills | `/reload-skills` (Telegram **or** CLI) | no |
| `instances/<name>.runtime.env` (**container env**) | `./hermesctl restart <name>` | **yes** |

So the remote workflow is: have Hermes edit `config.yaml`/`.env` under `/opt/data`,
then send **`/restart`** over Telegram (it restarts the gateway under s6, which
re-reads both files). `/reload-mcp` and `/reload-skills` also work over Telegram;
`/reload` (.env into the running session) is **CLI-only**.

> **Only `runtime.env` needs a host-side recreate.** Compose env vars are baked
> in at container creation — nothing inside the container can change them. Keep
> there only the *bootstrap* secrets you rarely touch (e.g. the Telegram token:
> if it broke you couldn't fix it over Telegram anyway). Put everything else in
> `config.yaml`/`.env` so it's reloadable from chat. This harness sets
> `HOME=/opt/data` so the supervised gateway actually reads those files
> (works around [#33913](https://github.com/NousResearch/hermes-agent/issues/33913));
> note env vars currently override `config.yaml` for the same key
> ([#11096](https://github.com/NousResearch/hermes-agent/issues/11096)), so keep
> secrets in `.env` and settings in `config.yaml`.

> **Remote recreate (advanced, opt-in).** To apply even `runtime.env` changes
> without SSH, mount the host Docker socket into the container via a
> `docker-compose.override.yml` (`- /var/run/docker.sock:/var/run/docker.sock`)
> so Hermes can run `docker compose up -d --force-recreate` on itself —
> **detached**, so the command outlives the container it replaces. The socket is
> effectively host root; only do this on a trusted single-tenant box.

## Common commands

```bash
./hermesctl ls                         # list instances, ports, status
./hermesctl up <name>                  # start
./hermesctl down <name>                # stop + remove containers (data kept)
./hermesctl restart <name>
./hermesctl logs <name>                # follow logs (Ctrl-C to detach)
./hermesctl upgrade <name>             # pull latest image + recreate (rebuilds hermes-coding)
./hermesctl build                      # build the Hermes + coding-agents image
./hermesctl gbrain-setup <name>        # init gbrain + register it as an MCP server
./hermesctl exec <name> hermes version
./hermesctl exec <name> hermes profile create coder   # built-in profiles
./hermesctl shell <name>               # interactive shell in the container
./hermesctl rm <name>                  # remove instance config (keeps ./data/<name>)
./hermesctl all up | down | pull | upgrade | restart | status
```

Prefer raw Compose? Everything is a thin wrapper around, e.g.:

```bash
INSTANCE=default HERMES_UID=$(id -u) HERMES_GID=$(id -g) \
  docker compose -p hermes-default --env-file instances/default.env up -d
```

## Notes & gotchas

- **Permissions.** `hermesctl` runs the container as your host `uid:gid` and
  pre-creates `data/<name>/` so bind-mounted files stay editable on the host.
  On a NAS/synology, set `HERMES_UID`/`HERMES_GID` in your shell to the owning
  IDs before running.
- **Security.** Ports bind to `127.0.0.1` by default. `API_SERVER_KEY` is
  required whenever the API server is enabled, even on loopback. Before setting
  `BIND_HOST=0.0.0.0`, enable dashboard basic auth, and never set
  `HERMES_DASHBOARD_INSECURE=1` on an exposed host.
- **Healthcheck.** The `healthcheck:` block in `docker-compose.yml` ships
  commented out: container port `8642` only listens once the API server is
  enabled, so on a default install the probe would report a healthy gateway as
  `unhealthy`. Uncomment it after enabling the API server (needs `python3` in
  the image).
- **Upgrades.** `./hermesctl all upgrade` pulls the latest image and recreates
  every instance; data in `./data/<name>` is preserved.
