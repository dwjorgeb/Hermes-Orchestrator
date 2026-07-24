# Hermes Agent + coding-agent CLIs + gbrain — derived image.
#
# Build with:   ./hermesctl build          (tags hermes-coding:latest)
# Use it:       set HERMES_IMAGE=hermes-coding:latest in instances/<name>.env,
#               then ./hermesctl restart <name>
# Upgrade:      ./hermesctl upgrade <name> rebuilds this image automatically
#               (with --pull) for instances that use the hermes-coding tag.
#
# Installs the CLIs that Hermes' bundled autonomous-ai-agents skills drive
# in-container via the terminal tool, plus a knowledge "brain" MCP server:
#   - @anthropic-ai/claude-code  -> claude-code skill (`claude -p '<task>'`)
#   - @openai/codex              -> codex skill (`codex exec '<task>'`, pty=true)
#   - opencode-ai                -> opencode CLI (`opencode run '<task>'`)
#   - gbrain (Bun/TypeScript)    -> MCP server (`gbrain serve`, stdio) for
#                                   Hermes + Claude Code + Codex. Wire it once
#                                   with `./hermesctl gbrain-setup <name>`.
# Auth lives in instances/<name>.runtime.env — see README "Coding agents" and
# "gbrain (knowledge layer)".
#
# Note: the coding agents run as in-container CLIs because Hermes has no ACP
# *client* for them yet (its ACP is server-side, for editors), and ACP's only
# stable transport is stdio (client spawns the agent in-process) — so a sidecar
# service has nothing to connect to. claude-agent-acp is preinstalled so that
# when Hermes ships its generalized ACP client (NousResearch/hermes-agent
# #5257, which adds claude-acp/codex-acp providers — both unmerged today),
# switching is just an env var + provider change.

ARG HERMES_BASE=nousresearch/hermes-agent:latest
FROM ${HERMES_BASE}

# Persistent config/data dirs for the coding agents and gbrain. Absolute paths
# under the /opt/data volume so they survive container recreate (and sidestep
# the s6-supervised HOME quirk that bites file-based config). gbrain stores its
# data at $GBRAIN_HOME/.gbrain (=/opt/data/.gbrain). BUN_INSTALL is a system
# path so both `bun` and the bun-global `gbrain` bin land in /usr/local/bun/bin.
ENV CLAUDE_CONFIG_DIR=/opt/data/claude \
    CODEX_HOME=/opt/data/codex \
    OPENCODE_CONFIG_DIR=/opt/data/opencode \
    GBRAIN_HOME=/opt/data \
    BUN_INSTALL=/usr/local/bun \
    PATH=/usr/local/bun/bin:$PATH

USER root

# Coding-agent CLIs (node/npm — present in the base image).
RUN npm install -g \
      @anthropic-ai/claude-code \
      @openai/codex \
      opencode-ai \
      @agentclientprotocol/claude-agent-acp \
 && npm cache clean --force

# Bun + gbrain (github.com/garrytan/gbrain). gbrain is a Bun/TypeScript MCP
# server and needs Bun (>=1.3.10), which the base image lacks. Installing with
# BUN_INSTALL=/usr/local/bun puts `bun` and the bun-global `gbrain` bin in
# /usr/local/bun/bin (already on PATH above) for the non-root runtime user.
# pglite (gbrain's embedded Postgres) is pure WASM — no system libs needed.
# The gbrain store/init is a RUNTIME step (writes to the /opt/data volume) —
# done by `./hermesctl gbrain-setup`, not here.
# curl/unzip/ca-certificates: for the Bun installer below. tmux: the claude-code
# and codex skills use a tmux PTY for interactive (non-print) orchestration.
# pandoc + weasyprint: the code-audit skill renders its markdown report to PDF
# (weasyprint as engine — no TeX toolchain needed; wkhtmltopdf is gone from
# newer Debian).
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      curl unzip ca-certificates tmux pandoc weasyprint \
 && rm -rf /var/lib/apt/lists/* \
 && curl -fsSL https://bun.sh/install | bash -s "bun-v1.3.10" \
 && bun install -g github:garrytan/gbrain \
 && bun --version && command -v gbrain

# Leave PID 1 as root (do NOT add `USER hermes`): the base image runs
# s6-overlay as root so it can chown /opt/data to HERMES_UID and then drop
# privileges to run the gateway as that user. Forcing a non-root USER here
# breaks that — the boot can't chown and fails with EPERM on /opt/data.
# The install RUNs above already ran as root via the explicit `USER root`.
