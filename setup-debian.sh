#!/usr/bin/env bash
set -euo pipefail

if [ "$EUID" -eq 0 ]; then
  echo "ERROR: do not run this script as root. Run it as your normal user; sudo will be invoked only for apt." >&2
  exit 1
fi

DOTFILES_DIR="$(cd "$(dirname "$0")" && pwd)"
# Headless server subset — GUI packages (ghostty, zed, hypr, keyd, karabiner) are intentionally excluded.
PACKAGES=(zsh tmux git claude omp antigravity starship nvim bin herdr ssh)

echo "==> Dotfiles setup (Debian) from $DOTFILES_DIR"

# ──────────────────────────────────────────
# 1. Install apt packages
#    CORE must succeed; EXTRAS are best-effort (name/availability varies by release).
# ──────────────────────────────────────────
CORE_PKGS=(stow zsh tmux git curl ca-certificates unzip jq neovim)
EXTRA_PKGS=(zsh-syntax-highlighting zsh-autosuggestions eza bat fzf zoxide ripgrep fd-find btop inotify-tools direnv rbenv seafile-cli)

# remote-eduvia container (Eduvia dev box): the platform owns ~/.omp/agent/models.yml (per-dev AI key,
# rewritten by `remote-eduvia-admin ai-sync`) and the shell env (/etc/profile.d/remote-eduvia.sh).
REMOTE_EDUVIA=false
[ -d /etc/remote-eduvia ] && REMOTE_EDUVIA=true

echo "==> Installing apt packages (core)..."
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${CORE_PKGS[@]}"

echo "==> Installing apt packages (extras, best-effort)..."
for p in "${EXTRA_PKGS[@]}"; do
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$p" \
    || echo "   (skip: $p not available)"
done

# Debian ships bat as `batcat` and fd as `fdfind` — expose the canonical names on PATH.
mkdir -p "$HOME/.local/bin"
if command -v batcat >/dev/null 2>&1 && [ ! -e "$HOME/.local/bin/bat" ]; then ln -s "$(command -v batcat)" "$HOME/.local/bin/bat"; fi
if command -v fdfind >/dev/null 2>&1 && [ ! -e "$HOME/.local/bin/fd" ]; then ln -s "$(command -v fdfind)" "$HOME/.local/bin/fd"; fi

# tea (Gitea CLI) — no apt package; install the official static binary to ~/.local/bin.
if ! command -v tea >/dev/null 2>&1; then
  echo "==> Installing tea (Gitea CLI)..."
  _tea_arch="$(dpkg --print-architecture 2>/dev/null || uname -m)"
  case "$_tea_arch" in
    amd64|x86_64)  _tea_arch=amd64 ;;
    arm64|aarch64) _tea_arch=arm64 ;;
    *)             _tea_arch=amd64 ;;
  esac
  _tea_ver="$(curl -fsS -m 20 'https://gitea.com/api/v1/repos/gitea/tea/releases?limit=1' | jq -r '.[0].tag_name' 2>/dev/null | sed 's/^v//')"
  if [ -n "${_tea_ver:-}" ] && [ "$_tea_ver" != "null" ] && \
     curl -fsSL -m 60 "https://dl.gitea.com/tea/${_tea_ver}/tea-${_tea_ver}-linux-${_tea_arch}" -o "$HOME/.local/bin/tea"; then
    chmod +x "$HOME/.local/bin/tea"
  else
    echo "  ! tea install failed — grab a binary from https://dl.gitea.com/tea/ manually." >&2
    rm -f "$HOME/.local/bin/tea"
  fi
fi

# ──────────────────────────────────────────
# 2. Install Oh My Zsh if missing (KEEP_ZSHRC so it never clobbers the stowed ~/.zshrc)
# ──────────────────────────────────────────
if [ ! -d "$HOME/.oh-my-zsh" ]; then
  echo "==> Installing Oh My Zsh..."
  RUNZSH=no CHSH=no KEEP_ZSHRC=yes \
    sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
fi

# ──────────────────────────────────────────
# 3. Install bun if missing
# ──────────────────────────────────────────
if [ ! -d "$HOME/.bun" ]; then
  echo "==> Installing bun..."
  curl -fsSL https://bun.sh/install | bash || echo "   (bun install skipped)"
fi

# ──────────────────────────────────────────
# 4. Install TPM (tmux plugin manager) if missing
# ──────────────────────────────────────────
if [ ! -d "$HOME/.tmux/plugins/tpm" ]; then
  echo "==> Installing TPM..."
  git clone https://github.com/tmux-plugins/tpm "$HOME/.tmux/plugins/tpm"
fi

# ──────────────────────────────────────────
# 5. Stow packages (headless subset)
#    Free the ~/.zshrc / ~/.gitconfig slots if non-symlink templates snuck in.
# ──────────────────────────────────────────
for f in .zshrc .gitconfig; do
  if [ -f "$HOME/$f" ] && [ ! -L "$HOME/$f" ]; then
    mv "$HOME/$f" "$HOME/$f.pre-stow.bak"
  fi
done
echo "==> Stowing dotfiles..."
cd "$DOTFILES_DIR"
# herdr-app and .gemini/config write machine-local state next to their config: real folders,
# so stow links only the individual files/symlinks, never the whole folder into the repo.
mkdir -p "$HOME/.config/herdr-app/mods" "$HOME/.config/herdr-app/layouts" "$HOME/.gemini/config"
for pkg in "${PACKAGES[@]}"; do
  echo "  - $pkg"
  stow_opts=()
  if [ "$pkg" = omp ] && $REMOTE_EDUVIA; then stow_opts=(--ignore='models\.yml'); fi
  stow -v --target="$HOME" --restow "${stow_opts[@]}" "$pkg"
done

if $REMOTE_EDUVIA; then
  echo "==> remote-eduvia container: platform env + Eduvia git identity..."
  cat >"$HOME/.zshrc.local" <<'EOF'
# remote-eduvia: env owned by the platform (PATH, BROWSER=open, EDITOR, NODE_OPTIONS, restore.env)
[ -r /etc/profile.d/remote-eduvia.sh ] && . /etc/profile.d/remote-eduvia.sh
EOF
  [ -d "$HOME/eduvia/.git" ] && git -C "$HOME/eduvia" config user.email arthur@eduvia.app
fi

# ──────────────────────────────────────────
# 5b. Skills (OMP) + Seafile drive (secrets lib only; content on demand)
#    Skills travel via git (stow → ~/.claude/skills), exposed to OMP's native
#    provider through ~/.omp/agent/skills. Secrets: the dedicated `secrets`
#    library holds every token/.env at its root; it is exposed at ~/.secrets.
#    Fresh-machine bootstrap (token lives inside the secrets lib, provide once):
#      SEAFILE_URL=https://drive.nobrega.fr SEAFILE_TOKEN=<token> ./setup-debian.sh
# ──────────────────────────────────────────
echo "==> Linking skills for OMP..."
mkdir -p "$HOME/.omp/agent"
ln -sfn "$HOME/.claude/skills" "$HOME/.omp/agent/skills"
# gdp skill (GDP Eduvia) lives in the eduplanner repo; link it from whichever Eduvia checkout exists.
for _ep in "$HOME/Documents/eduvia/eduplanner" "$HOME/eduvia/eduplanner"; do
  if [ -d "$_ep/docs/agents/gdp" ]; then ln -sfn "$_ep/docs/agents/gdp" "$HOME/.claude/skills/gdp"; break; fi
done

echo "==> Registering local MCP servers for OMP..."
OMP_MCP="$HOME/.omp/agent/mcp.json"
if command -v jq >/dev/null 2>&1; then
  [ -f "$OMP_MCP" ] || echo '{"mcpServers":{}}' >"$OMP_MCP"
  for srv in dolibarr vikunja; do
    script="$HOME/.claude/mcp-servers/$srv/server.mjs"   # resolved absolute (OMP does not reliably expand ${HOME} in args)
    tmp="$(mktemp)"
    if jq --arg name "$srv" --arg s "$script" \
         '.mcpServers[$name] = {type:"stdio", command:"node", args:[$s]}' \
         "$OMP_MCP" >"$tmp"; then mv "$tmp" "$OMP_MCP"; else rm -f "$tmp"; fi
  done
  tmp="$(mktemp)"   # notion: npx wrapper that loads ~/.secrets/notion.env
  if jq --arg s "$HOME/.claude/mcp-servers/notion/run.sh" \
       '.mcpServers.notion = {type:"stdio", command:"sh", args:[$s]}' \
       "$OMP_MCP" >"$tmp"; then mv "$tmp" "$OMP_MCP"; else rm -f "$tmp"; fi
  # Remote MCP servers: auth read at runtime from ~/.secrets (no secret lands in mcp.json).
  tmp="$(mktemp)"
  if jq '.mcpServers.gdp = {type:"http", url:"https://planner.eduvia.dev/api/mcp",
           headers:{Authorization:"!printf '\''Bearer %s'\'' \"$(sed -n '\''s/^EDUVIA_AGENT_TOKEN=//p'\'' \"$HOME/.secrets/eduplanner.env\")\""}}
         | .mcpServers.cloudinary = {type:"http", url:"https://asset-management.mcp.cloudinary.com/mcp",
           headers:{"cloudinary-url":"!sed -n '\''s/^CLOUDINARY_URL=//p'\'' \"$HOME/.secrets/cloudinary.env\""}}' \
       "$OMP_MCP" >"$tmp"; then mv "$tmp" "$OMP_MCP"; else rm -f "$tmp"; fi
else
  echo "   (jq absent — add servers by hand, cf. ~/.claude/mcp-servers/*/mcp.example.json)"
fi

echo "==> Seafile secrets bootstrap..."
SEAFILE_CLIENT_DIR="$HOME/seafile-client"
SEAFILE_CHECKOUT_DIR="$SEAFILE_CLIENT_DIR/seafile"
SEAFILE_SECRETS_DIR="$SEAFILE_CHECKOUT_DIR/secrets"   # local checkout of the `secrets` lib

if [ -z "${SEAFILE_TOKEN:-}" ] && [ -r "$HOME/.secrets/seafile.env" ]; then
  # shellcheck disable=SC1090
  set -a; . "$HOME/.secrets/seafile.env"; set +a
fi

if [ -n "${SEAFILE_TOKEN:-}" ] && [ -n "${SEAFILE_URL:-}" ]; then
  if ! command -v seaf-cli >/dev/null 2>&1; then
    echo "  ! seaf-cli not found — for local sync: sudo apt-get install -y seafile-cli" >&2
    echo "    (drive API access via the token works without it.)" >&2
  fi
  if command -v seaf-cli >/dev/null 2>&1 && [ ! -d "$SEAFILE_SECRETS_DIR" ]; then
    mkdir -p "$SEAFILE_CHECKOUT_DIR"
    [ -d "$HOME/.ccnet" ] || seaf-cli init -d "$SEAFILE_CLIENT_DIR" >/dev/null 2>&1 || true
    seaf-cli start >/dev/null 2>&1 || true
    sleep 2
    _sf_hdr="Authorization: Token $SEAFILE_TOKEN"
    _sf_user="$(curl -fsS --max-time 20 -H "$_sf_hdr" "$SEAFILE_URL/api2/account/info/" 2>/dev/null | jq -r '.email // empty' 2>/dev/null || true)"
    _sf_id="$(curl -fsS --max-time 20 -H "$_sf_hdr" "$SEAFILE_URL/api2/repos/" 2>/dev/null | jq -r '[.[]|select(.name=="secrets")][0].id // empty' 2>/dev/null || true)"
    if [ -n "$_sf_user" ] && [ -n "$_sf_id" ]; then
      echo "  - syncing secrets library"
      seaf-cli download -l "$_sf_id" -s "$SEAFILE_URL" -d "$SEAFILE_CHECKOUT_DIR" -u "$_sf_user" -T "$SEAFILE_TOKEN" >/dev/null 2>&1 || true
      for _ in $(seq 1 15); do if [ -d "$SEAFILE_SECRETS_DIR" ]; then break; fi; sleep 1; done
    else
      echo "  ! Could not resolve the secrets lib via Seahub; check token/URL." >&2
    fi
  fi
else
  echo "  - No Seafile token — drive & token-based skills inactive."
  echo "    Bootstrap once (out-of-band), then re-run:"
  echo "      SEAFILE_URL=https://drive.nobrega.fr SEAFILE_TOKEN=<token> ./setup-debian.sh"
fi

# ~/.secrets → the synced secrets checkout (single source, propagated via drive).
if [ -d "$SEAFILE_SECRETS_DIR" ]; then
  if [ ! -e "$HOME/.secrets" ] || [ -L "$HOME/.secrets" ]; then
    ln -sfn "$SEAFILE_SECRETS_DIR" "$HOME/.secrets"
  else
    echo "  ! ~/.secrets is a real dir; move its files into the 'secrets' lib, then:" >&2
    echo "      rm -rf ~/.secrets && ln -sfn '$SEAFILE_SECRETS_DIR' ~/.secrets" >&2
  fi
fi

# ── 2brain: mémoire persistante multi-agents (synchronisée partout, comme secrets) ──
SEAFILE_2BRAIN_DIR="$SEAFILE_CHECKOUT_DIR/2brain"
if [ -n "${SEAFILE_TOKEN:-}" ] && [ -n "${SEAFILE_URL:-}" ] && command -v seaf-cli >/dev/null 2>&1; then
  if [ ! -d "$SEAFILE_2BRAIN_DIR" ]; then
    echo "==> Syncing 2brain memory library..."
    seaf-cli start >/dev/null 2>&1 || true
    _b_hdr="Authorization: Token $SEAFILE_TOKEN"
    _b_user="$(curl -fsS --max-time 20 -H "$_b_hdr" "$SEAFILE_URL/api2/account/info/" 2>/dev/null | jq -r '.email // empty' 2>/dev/null || true)"
    _b_id="$(curl -fsS --max-time 20 -H "$_b_hdr" "$SEAFILE_URL/api2/repos/" 2>/dev/null | jq -r '[.[]|select(.name=="2brain")][0].id // empty' 2>/dev/null || true)"
    if [ -n "$_b_user" ] && [ -n "$_b_id" ]; then
      seaf-cli download -l "$_b_id" -s "$SEAFILE_URL" -d "$SEAFILE_CHECKOUT_DIR" -u "$_b_user" -T "$SEAFILE_TOKEN" >/dev/null 2>&1 || true
      for _ in $(seq 1 15); do [ -d "$SEAFILE_2BRAIN_DIR" ] && break; sleep 1; done
    else
      echo "  ! Could not resolve the 2brain lib via Seahub; check token/URL." >&2
    fi
  fi
fi
# ~/2brain → the synced 2brain checkout (never clobber a real dir, never dangle).
if [ -d "$SEAFILE_2BRAIN_DIR" ]; then
  if [ ! -e "$HOME/2brain" ] || [ -L "$HOME/2brain" ]; then
    ln -sfn "$SEAFILE_2BRAIN_DIR" "$HOME/2brain"
  else
    echo "  ! ~/2brain is a real dir; move its files into the '2brain' lib, then symlink it." >&2
  fi
fi

# Keep the Seafile daemon running across reboots (user unit; needs lingering for headless boxes).
if [ -d "$HOME/.ccnet" ] && command -v seaf-cli >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
  mkdir -p "$HOME/.config/systemd/user"
  cat >"$HOME/.config/systemd/user/seafile.service" <<'EOF'
[Unit]
Description=Seafile sync daemon (secrets, 2brain)
After=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/bin/seaf-cli start
ExecStop=/usr/bin/seaf-cli stop

[Install]
WantedBy=default.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable seafile.service >/dev/null 2>&1 || true
  sudo loginctl enable-linger "$USER" >/dev/null 2>&1 || true
fi
mkdir -p "$HOME/2brain-scratch"   # local, jamais synchronisé (travail jetable des agents)

# ── Gitea (tea) login for project management (Eduvia) ──────────────────
# Wire `tea` to git.eduvia.dev from ~/.secrets/gitea.env (no-op until synced).
# Plane uses the stowed `plane` wrapper, which reads ~/.secrets/plane.env.
if [ -x "$DOTFILES_DIR/bin/.local/bin/gitea-login" ]; then
  echo "==> Configuring Gitea (tea) login..."
  "$DOTFILES_DIR/bin/.local/bin/gitea-login" || true
fi

# Langfuse (observabilité des agents, ai.nobrega.fr) : no-op tant que ~/.secrets/langfuse.env est absent.
if [ -x "$DOTFILES_DIR/bin/.local/bin/langfuse-agents" ]; then
  echo "==> Wiring agents to Langfuse..."
  "$DOTFILES_DIR/bin/.local/bin/langfuse-agents" || true
fi

# ──────────────────────────────────────────
# 6. Set zsh as default shell if needed
# ──────────────────────────────────────────
if [ "$SHELL" != "$(command -v zsh)" ]; then
  echo "==> Setting zsh as default shell..."
  sudo chsh -s "$(command -v zsh)" "$USER"
fi

echo ""
echo "==> Done! Restart your shell or run: exec zsh"
echo "==> For tmux plugins, open tmux and press: prefix + I"
