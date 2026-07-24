#!/usr/bin/env bash
# =============================================================================
#  Elyaitra + SentinelML — One-command startup
#  Usage: ./start.sh
#  Flags: --no-sentinel   skip SentinelML (faster startup, no ML deps needed)
#         --install        re-run pip + npm install before starting
#         --prod           build frontend for production instead of dev server
# =============================================================================

set -euo pipefail

# ── Colour helpers ────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

info()    { echo -e "${CYAN}[INFO]${RESET}  $*"; }
success() { echo -e "${GREEN}[OK]${RESET}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
error()   { echo -e "${RED}[ERROR]${RESET} $*"; }
header()  { echo -e "\n${BOLD}$*${RESET}"; }

# ── Parse flags ───────────────────────────────────────────────────────────────
RUN_SENTINEL=true
INSTALL=false
PROD=false

for arg in "$@"; do
  case $arg in
    --no-sentinel) RUN_SENTINEL=false ;;
    --install)     INSTALL=true ;;
    --prod)        PROD=true ;;
    --help|-h)
      echo "Usage: ./start.sh [--no-sentinel] [--install] [--prod]"
      exit 0 ;;
  esac
done

# ── Resolve script location (works wherever you run it from) ──────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="$SCRIPT_DIR/backend"
FRONTEND_DIR="$SCRIPT_DIR/frontend"
SENTINEL_DIR="$SCRIPT_DIR/SentinelML-main/backend"

# ── Port map ──────────────────────────────────────────────────────────────────
BACKEND_PORT=8001
SENTINEL_PORT=8003
FRONTEND_PORT=8080

# ── PID tracking (for clean shutdown on Ctrl+C) ───────────────────────────────
PIDS=()

cleanup() {
  echo ""
  header "Shutting down all services…"
  for pid in "${PIDS[@]}"; do
    if kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null && info "Stopped PID $pid"
    fi
  done
  success "All services stopped. Goodbye!"
  exit 0
}

trap cleanup SIGINT SIGTERM

# ── Helper: kill anything already on a port ───────────────────────────────────
free_port() {
  local port=$1
  # lsof can return multiple PIDs (newline or space separated) — handle all of them
  local pids
  pids=$(lsof -ti tcp:"$port" 2>/dev/null || true)
  if [[ -n "$pids" ]]; then
    warn "Port $port is in use — killing existing processes…"
    echo "$pids" | tr '\n' ' ' | xargs -r kill -9 2>/dev/null || true
    # Wait until the port is actually released (up to 5s)
    local waited=0
    while lsof -ti tcp:"$port" &>/dev/null; do
      sleep 0.3
      waited=$((waited + 1))
      [[ $waited -ge 17 ]] && break
    done
  fi
}

# ── Helper: wait until a port accepts connections ─────────────────────────────
wait_for_port() {
  local name=$1 port=$2 timeout=${3:-30}
  local elapsed=0
  info "Waiting for $name on port $port…"
  while ! nc -z localhost "$port" 2>/dev/null; do
    sleep 1
    elapsed=$((elapsed + 1))
    if [[ $elapsed -ge $timeout ]]; then
      error "$name did not start within ${timeout}s — check the log above"
      return 1
    fi
  done
  success "$name is up on http://localhost:$port"
}

# ═════════════════════════════════════════════════════════════════════════════
#  PREFLIGHT
# ═════════════════════════════════════════════════════════════════════════════
header "🔍 Preflight checks"

# Python
if ! command -v python3 &>/dev/null; then
  error "python3 not found. Install Python 3.11+ and try again."
  exit 1
fi
PY_VERSION=$(python3 -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')")
info "Python $PY_VERSION found"

# Node / npm
if ! command -v node &>/dev/null; then
  error "node not found. Install Node.js 18+ and try again."
  exit 1
fi
info "Node $(node --version) / npm $(npm --version) found"

# nc (used for port-readiness check)
if ! command -v nc &>/dev/null; then
  warn "nc (netcat) not found — port-wait checks will be skipped"
  wait_for_port() { sleep 3; success "$1 should be up on port $2 (no nc to verify)"; }
fi

# ═════════════════════════════════════════════════════════════════════════════
#  ENV FILES — auto-create from examples if missing
# ═════════════════════════════════════════════════════════════════════════════
header "📋 Environment files"

if [[ ! -f "$BACKEND_DIR/.env" ]]; then
  if [[ -f "$BACKEND_DIR/.env.example" ]]; then
    cp "$BACKEND_DIR/.env.example" "$BACKEND_DIR/.env"
    warn "Created backend/.env from .env.example — edit it before going to production!"
  else
    warn "No backend/.env found and no .env.example to copy. Backend may crash."
  fi
else
  success "backend/.env exists"
fi

if [[ ! -f "$FRONTEND_DIR/.env" ]]; then
  if [[ -f "$FRONTEND_DIR/.env.example" ]]; then
    cp "$FRONTEND_DIR/.env.example" "$FRONTEND_DIR/.env"
    info "Created frontend/.env from .env.example"
  else
    info "No frontend/.env — Vite dev proxy will handle API routing (fine for local dev)"
  fi
else
  success "frontend/.env exists"
fi

# ═════════════════════════════════════════════════════════════════════════════
#  BACKEND — Python venv + install
# ═════════════════════════════════════════════════════════════════════════════
header "🐍 Backend (FastAPI — port $BACKEND_PORT)"

cd "$BACKEND_DIR"

# Create venv if missing
if [[ ! -d "venv" ]]; then
  info "Creating Python virtual environment…"
  python3 -m venv venv
  INSTALL=true  # force install on first run
fi

# Activate venv
# shellcheck source=/dev/null
source venv/bin/activate

if [[ "$INSTALL" == true ]]; then
  info "Installing backend dependencies (this may take a minute)…"
  pip install --quiet --upgrade pip
  pip install --quiet -r requirements.txt
  success "Backend dependencies installed"
fi

free_port "$BACKEND_PORT"

info "Starting backend on port $BACKEND_PORT…"
uvicorn app.main:app \
  --host 0.0.0.0 \
  --port "$BACKEND_PORT" \
  --reload \
  --log-level info \
  2>&1 | sed 's/^/[BACKEND] /' &
BACKEND_PID=$!
PIDS+=("$BACKEND_PID")

deactivate
cd "$SCRIPT_DIR"

wait_for_port "Backend" "$BACKEND_PORT" 180

# ═════════════════════════════════════════════════════════════════════════════
#  SENTINELML — separate venv + install (optional)
# ═════════════════════════════════════════════════════════════════════════════
if [[ "$RUN_SENTINEL" == true ]]; then
  header "🛡️  SentinelML (ML backend — port $SENTINEL_PORT)"

  if [[ ! -d "$SENTINEL_DIR" ]]; then
    warn "SentinelML directory not found at $SENTINEL_DIR — skipping"
    RUN_SENTINEL=false
  else
    cd "$SENTINEL_DIR"

    if [[ ! -d "venv" ]]; then
      info "Creating SentinelML virtual environment…"
      python3 -m venv venv
      INSTALL=true
    fi

    source venv/bin/activate

    if [[ "$INSTALL" == true ]]; then
      if [[ -f "requirements.txt" ]]; then
        info "Installing SentinelML dependencies…"
        pip install --quiet --upgrade pip
        pip install --quiet -r requirements.txt
        success "SentinelML dependencies installed"
      else
        warn "SentinelML has no requirements.txt — skipping install (see TASKS_PROMPT.md task A-004)"
      fi
    fi

    free_port "$SENTINEL_PORT"

    info "Starting SentinelML on port $SENTINEL_PORT…"
    uvicorn main:app \
      --host 0.0.0.0 \
      --port "$SENTINEL_PORT" \
      --log-level warning \
      2>&1 | sed 's/^/[SENTINEL] /' &
    SENTINEL_PID=$!
    PIDS+=("$SENTINEL_PID")

    deactivate
    cd "$SCRIPT_DIR"

    wait_for_port "SentinelML" "$SENTINEL_PORT" 180
  fi
fi

# ═════════════════════════════════════════════════════════════════════════════
#  FRONTEND — npm install + vite dev (or build+preview)
# ═════════════════════════════════════════════════════════════════════════════
header "⚡ Frontend (Vite — port $FRONTEND_PORT)"

cd "$FRONTEND_DIR"

if [[ ! -d "node_modules" ]] || [[ "$INSTALL" == true ]]; then
  info "Installing frontend dependencies (npm install)…"
  npm install --silent
  success "Frontend dependencies installed"
fi

free_port "$FRONTEND_PORT"

# ── Fix Linux inotify watcher limit (causes ENOSPC on large projects) ─────────
# Vite watches every file in src/ for hot-reload; the default Linux limit is
# only 8192 watchers which is too low for this monorepo.
CURRENT_WATCHERS=$(cat /proc/sys/fs/inotify/max_user_watches 2>/dev/null || echo 0)
if [[ "$CURRENT_WATCHERS" -lt 524288 ]]; then
  info "Increasing inotify file-watcher limit ($CURRENT_WATCHERS -> 524288)..."
  if sudo -n sysctl -w fs.inotify.max_user_watches=524288 >/dev/null 2>&1; then
    success "inotify limit raised -- Vite hot-reload will work correctly"
  else
    warn "Could not raise inotify limit automatically (needs sudo)."
    warn "Run this once to fix permanently:"
    warn "  echo fs.inotify.max_user_watches=524288 | sudo tee -a /etc/sysctl.conf && sudo sysctl -p"
    warn "Or for this session only:  sudo sysctl -w fs.inotify.max_user_watches=524288"
    warn "Continuing anyway -- Vite may crash with ENOSPC if the limit is hit."
  fi
fi

if [[ "$PROD" == true ]]; then
  info "Building frontend for production…"
  npm run build
  info "Serving production build on port $FRONTEND_PORT…"
  npm run preview -- --port "$FRONTEND_PORT" 2>&1 | sed 's/^/[FRONTEND] /' &
else
  info "Starting Vite dev server on port $FRONTEND_PORT…"
  # Use polling if we couldn't raise the watcher limit to prevent ENOSPC
  if [[ "$CURRENT_WATCHERS" -lt 524288 ]]; then
    info "Using CHOKIDAR_USEPOLLING=true to bypass file watcher limits"
    CHOKIDAR_USEPOLLING=true npm run dev 2>&1 | sed 's/^/[FRONTEND] /' &
  else
    npm run dev 2>&1 | sed 's/^/[FRONTEND] /' &
  fi
fi

FRONTEND_PID=$!
PIDS+=("$FRONTEND_PID")

cd "$SCRIPT_DIR"

wait_for_port "Frontend" "$FRONTEND_PORT" 180

# ═════════════════════════════════════════════════════════════════════════════
#  READY
# ═════════════════════════════════════════════════════════════════════════════
echo ""
echo -e "${GREEN}${BOLD}╔══════════════════════════════════════════════╗${RESET}"
echo -e "${GREEN}${BOLD}║         ✅  All services are running          ║${RESET}"
echo -e "${GREEN}${BOLD}╠══════════════════════════════════════════════╣${RESET}"
echo -e "${GREEN}${BOLD}║${RESET}  🌐 Frontend   →  http://localhost:$FRONTEND_PORT     ${GREEN}${BOLD}║${RESET}"
echo -e "${GREEN}${BOLD}║${RESET}  🐍 Backend    →  http://localhost:$BACKEND_PORT     ${GREEN}${BOLD}║${RESET}"
if [[ "$RUN_SENTINEL" == true ]]; then
echo -e "${GREEN}${BOLD}║${RESET}  🛡️  SentinelML  →  http://localhost:$SENTINEL_PORT     ${GREEN}${BOLD}║${RESET}"
fi
echo -e "${GREEN}${BOLD}║${RESET}  📖 API docs   →  http://localhost:$BACKEND_PORT/docs ${GREEN}${BOLD}║${RESET}"
echo -e "${GREEN}${BOLD}╚══════════════════════════════════════════════╝${RESET}"
# ── Keep script alive so Ctrl+C triggers cleanup ──────────────────────────────
wait
