#!/usr/bin/env bash
# All-in-one interactive and unattended HTTPS installer for Toi Yêu Yuri Online Judge (TYYOJ).
set -euo pipefail

ORG_SLUG="toiyeuyuriiiiionlinejudge"
MODE="prebuilt"
MODE_EXPLICIT=0
INSTALL_DIR="${HOME}/tyyoj"
DIR_EXPLICIT=0
PUBLIC_DOMAIN=""
DOMAIN_EXPLICIT=0
HTTP_PORT="7729"
PORT_EXPLICIT=0
BRIDGE_PORT="9999"
IMAGE_TAG="v1.1.0"
TAG_EXPLICIT=0
NO_EDIT=0
NON_INTERACTIVE=0
NO_AUTOSTART=0
SKIP_DEPS=0

usage() {
  cat <<'EOF'
Usage: install.sh [options]

All-in-one HTTPS installer for Toi Yêu Yuri Online Judge (TYYOJ).

Options:
  --mode <prebuilt|source>  Install mode (default: prebuilt)
  --dir <path>              Target installation directory (default: $HOME/tyyoj)
  --domain <domain>         Public domain for canonical URLs & SEO (e.g. oj.example.com)
  --port <port>             Host HTTP port (default: 7729)
  --bridge-port <port>      Host judge bridge TCP port (default: 9999)
  --tag <tag>               GHCR container image tag (default: v1.1.0)
  --no-edit                 Do not open nano to edit .env.production
  --non-interactive         Run without interactive prompts (implies --no-edit)
  --no-autostart            Skip configuring systemd --user auto-start unit
  --skip-deps               Skip system package dependency checks/installations
  -h, --help                Show this help text
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)
      [[ $# -ge 2 ]] || { echo "ERROR: --mode requires an argument" >&2; exit 2; }
      MODE="$2"; MODE_EXPLICIT=1; shift 2 ;;
    --mode=*)
      MODE="${1#--mode=}"; MODE_EXPLICIT=1; shift ;;
    --dir)
      [[ $# -ge 2 ]] || { echo "ERROR: --dir requires an argument" >&2; exit 2; }
      INSTALL_DIR="$2"; DIR_EXPLICIT=1; shift 2 ;;
    --dir=*)
      INSTALL_DIR="${1#--dir=}"; DIR_EXPLICIT=1; shift ;;
    --domain)
      [[ $# -ge 2 ]] || { echo "ERROR: --domain requires an argument" >&2; exit 2; }
      PUBLIC_DOMAIN="$2"; DOMAIN_EXPLICIT=1; shift 2 ;;
    --domain=*)
      PUBLIC_DOMAIN="${1#--domain=}"; DOMAIN_EXPLICIT=1; shift ;;
    --port)
      [[ $# -ge 2 ]] || { echo "ERROR: --port requires an argument" >&2; exit 2; }
      HTTP_PORT="$2"; PORT_EXPLICIT=1; shift 2 ;;
    --port=*)
      HTTP_PORT="${1#--port=}"; PORT_EXPLICIT=1; shift ;;
    --bridge-port)
      [[ $# -ge 2 ]] || { echo "ERROR: --bridge-port requires an argument" >&2; exit 2; }
      BRIDGE_PORT="$2"; shift 2 ;;
    --bridge-port=*)
      BRIDGE_PORT="${1#--bridge-port=}"; shift ;;
    --tag)
      [[ $# -ge 2 ]] || { echo "ERROR: --tag requires an argument" >&2; exit 2; }
      IMAGE_TAG="$2"; TAG_EXPLICIT=1; shift 2 ;;
    --tag=*)
      IMAGE_TAG="${1#--tag=}"; TAG_EXPLICIT=1; shift ;;
    --no-edit)
      NO_EDIT=1; shift ;;
    --non-interactive)
      NON_INTERACTIVE=1; NO_EDIT=1; shift ;;
    --no-autostart)
      NO_AUTOSTART=1; shift ;;
    --skip-deps|--no-deps)
      SKIP_DEPS=1; shift ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2 ;;
  esac
done

case "$MODE" in
  prebuilt|source) ;;
  *)
    echo "ERROR: Invalid --mode '$MODE' (expected 'prebuilt' or 'source')." >&2
    exit 2 ;;
esac

HAS_TTY=0
if [[ "$NON_INTERACTIVE" -eq 0 ]] && [[ -r /dev/tty && -w /dev/tty ]]; then
  if ( : </dev/tty >/dev/tty ) 2>/dev/null; then
    HAS_TTY=1
  fi
fi

prompt_tty() {
  local label="$1"
  local default_val="$2"
  local out_var="$3"
  local answer=""
  if [[ "$HAS_TTY" -eq 1 ]]; then
    printf "%s [%s]: " "$label" "$default_val" >/dev/tty
    IFS= read -r answer </dev/tty || true
  fi
  answer="${answer:-$default_val}"
  printf -v "$out_var" "%s" "$answer"
}

run_privileged() {
  if [[ "$(id -u)" -eq 0 ]]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    echo "ERROR: Installing OS packages requires root or sudo: $*" >&2
    return 1
  fi
}

node_major_version() {
  if ! command -v node >/dev/null 2>&1; then
    echo "0"
    return
  fi
  node -v 2>/dev/null | sed -E 's/^v([0-9]+).*/\1/' || echo "0"
}

ensure_dependencies() {
  local needed=(git curl podman nano zstd python3 openssl flock)
  local missing=()
  local cmd
  for cmd in "${needed[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done

  local have_compose=0
  if command -v podman-compose >/dev/null 2>&1; then
    have_compose=1
  elif command -v podman >/dev/null 2>&1 && podman compose version >/dev/null 2>&1; then
    have_compose=1
  fi
  local node_maj
  node_maj="$(node_major_version)"

  if (( ${#missing[@]} == 0 )) && [[ "$have_compose" -eq 1 ]] && [[ "$node_maj" -ge 20 ]] && command -v npm >/dev/null 2>&1; then
    echo "[ok] Host prerequisites ready (node v${node_maj}, podman $(podman --version | awk '{print $3}'))"
    return 0
  fi

  if [[ "$SKIP_DEPS" -eq 1 ]]; then
    if (( ${#missing[@]} > 0 )) || [[ "$have_compose" -eq 0 ]] || ! command -v npm >/dev/null 2>&1; then
      echo "ERROR: Missing required host dependencies and --skip-deps is set (missing: ${missing[*]})." >&2
      return 1
    fi
    return 0
  fi

  echo "[1/6] Installing missing host dependencies..."
  if command -v apt-get >/dev/null 2>&1; then
    run_privileged apt-get update -y
    run_privileged apt-get install -y git curl podman uidmap slirp4netns fuse-overlayfs nano zstd python3 python3-pip python3-venv openssl util-linux ca-certificates nodejs npm
  elif command -v dnf >/dev/null 2>&1; then
    run_privileged dnf install -y git curl podman podman-compose shadow-utils fuse-overlayfs nano zstd python3 openssl util-linux ca-certificates nodejs npm
  elif command -v pacman >/dev/null 2>&1; then
    run_privileged pacman -Sy --noconfirm --needed git curl podman podman-compose shadow fuse-overlayfs nano zstd python openssl util-linux ca-certificates nodejs npm
  else
    echo "ERROR: Unsupported Linux distribution for automatic dependency installation. Install manually: git curl podman podman-compose nodejs>=20 npm nano zstd python3 openssl util-linux." >&2
    return 1
  fi

  if ! command -v podman-compose >/dev/null 2>&1; then
    python3 -m venv "${HOME}/.local/share/tyyoj-compose-venv"
    "${HOME}/.local/share/tyyoj-compose-venv/bin/pip" install --quiet --upgrade "podman-compose>=1.5.0"
    mkdir -p "${HOME}/.local/bin"
    ln -sf "${HOME}/.local/share/tyyoj-compose-venv/bin/podman-compose" "${HOME}/.local/bin/podman-compose"
    export PATH="${HOME}/.local/bin:${PATH}"
  fi

  if [[ "$MODE" == "source" ]] && ! command -v cargo >/dev/null 2>&1; then
    echo "Installing Rust toolchain via rustup for source build..."
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path
    export PATH="${HOME}/.cargo/bin:${PATH}"
  fi
}

check_rootless_podman_env() {
  local uid
  uid="$(id -u)"
  if [[ "$uid" -ne 0 ]]; then
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/${uid}}"
    if ! grep -q "^${USER}:" /etc/subuid 2>/dev/null || ! grep -q "^${USER}:" /etc/subgid 2>/dev/null; then
      echo "WARN: Rootless Podman subuid/subgid mapping missing for ${USER}; run 'sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 ${USER}' if container startup fails." >&2
    fi
    if command -v systemctl >/dev/null 2>&1 && [[ -d "$XDG_RUNTIME_DIR" ]]; then
      systemctl --user enable --now podman.socket >/dev/null 2>&1 || true
    fi
  fi
}

write_secrets_into_env() {
  local template_file="$1"
  local env_file="$2"
  umask 077
  python3 - "$template_file" "$env_file" <<'PYEOF'
import os, pathlib, re, secrets, sys

tpl = pathlib.Path(sys.argv[1]).read_text()
out_path = pathlib.Path(sys.argv[2])

http_port = os.environ.get("TYYOJ_HTTP_PORT", "7729").strip() or "7729"
bridge_port = os.environ.get("TYYOJ_BRIDGE_PORT", "9999").strip() or "9999"
pub_domain = os.environ.get("TYYOJ_PUBLIC_DOMAIN", "").strip()
if not pub_domain:
    pub_domain = f"127.0.0.1:{http_port}"

is_local = pub_domain.startswith(("localhost", "127.0.0.1", "[::1]"))
pub_scheme = os.environ.get("TYYOJ_PUBLIC_SCHEME", "").strip() or ("http" if is_local else "https")
pub_base = os.environ.get("TYYOJ_PUBLIC_BASE_URL", "").strip() or f"{pub_scheme}://{pub_domain}"

pg_pw = secrets.token_hex(24)
redis_pw = secrets.token_hex(24)
jwt_sec = secrets.token_hex(32)
bridge_sec = secrets.token_hex(32)
camo_sec = secrets.token_hex(32)
bcast_sec = secrets.token_hex(32)
ide_sec = secrets.token_hex(32)
cf_sec = secrets.token_hex(32)
owner_pw = secrets.token_hex(18)

overrides = {
    "TYYOJ_PUBLIC_DOMAIN": pub_domain,
    "TYYOJ_PUBLIC_SCHEME": pub_scheme,
    "TYYOJ_PUBLIC_BASE_URL": pub_base,
    "TYYOJ_HTTP_PORT": http_port,
    "TYYOJ_BRIDGE_PORT": bridge_port,
    "TYYOJ_ALLOWED_ORIGINS": pub_base,
    "TYYOJ_PG_PASSWORD": pg_pw,
    "TYYOJ_DATABASE_URL": f"postgres://tyyoj:{pg_pw}@postgres:5432/tyyoj",
    "TYYOJ_REDIS_PASSWORD": redis_pw,
    "REDIS_PASSWORD": redis_pw,
    "TYYOJ_REDIS_URL": f"redis://:{redis_pw}@redis:6379/0",
    "TYYOJ_JWT_SECRET": jwt_sec,
    "TYYOJ_SESSION_SECRET": jwt_sec,
    "TYYOJ_BRIDGE_SECRET": bridge_sec,
    "TYYOJ_BRIDGE_AUTH_KEY": bridge_sec,
    "TYYOJ_INTERNAL_BROADCAST_SECRET": bcast_sec,
    "IDE_RUNNER_SECRET": ide_sec,
    "TYYOJ_CLOUDFLARED_ENCRYPTION_KEY": cf_sec,
    "TYYOJ_CAMO_KEY": camo_sec,
    "CAMO_KEY": camo_sec,
    "TYYOJ_OWNER_USERNAME": "owner",
    "TYYOJ_OWNER_EMAIL": "owner@example.com",
    "TYYOJ_OWNER_PASSWORD": owner_pw,
    "INITIAL_OWNER_USERNAME": "owner",
    "INITIAL_OWNER_EMAIL": "owner@example.com",
    "INITIAL_OWNER_PASSWORD": owner_pw,
    "TYYOJ_IMAGE_TAG": os.environ.get("TYYOJ_IMAGE_TAG", "v1.1.0"),
    "TYYOJ_PODMAN_SOCK": f"/run/user/{os.getuid()}/podman/podman.sock",
    "TYYOJ_BACKUP_HOST_DIR": f"{pathlib.Path.home()}/backups/tyyoj",
}

lines = []
for line in tpl.splitlines():
    m = re.match(r"^([A-Z0-9_]+)=(.*)$", line)
    if m and m.group(1) in overrides:
        lines.append(f"{m.group(1)}={overrides[m.group(1)]}")
    else:
        lines.append(line)

out_path.write_text("\n".join(lines) + "\n")
os.chmod(out_path, 0o600)
PYEOF
}

validate_env_file() {
  local env_file="$1"
  python3 - "$env_file" <<'PYEOF'
import pathlib, re, sys

text = pathlib.Path(sys.argv[1]).read_text()
kv = {}
for line in text.splitlines():
    s = line.strip()
    if not s or s.startswith("#") or "=" not in s:
        continue
    k, v = s.split("=", 1)
    kv[k.strip()] = v.strip().strip('"').strip("'")

required = [
    "TYYOJ_PG_PASSWORD",
    "TYYOJ_HTTP_PORT",
    "TYYOJ_BRIDGE_PORT",
]
for k in required:
    if not kv.get(k):
        print(f"ERROR: {k} is empty in {sys.argv[1]}", file=sys.stderr)
        sys.exit(1)

if not (kv.get("TYYOJ_REDIS_PASSWORD") or kv.get("REDIS_PASSWORD")):
    print("ERROR: TYYOJ_REDIS_PASSWORD is empty", file=sys.stderr)
    sys.exit(1)
if not (kv.get("TYYOJ_JWT_SECRET") or kv.get("TYYOJ_SESSION_SECRET")):
    print("ERROR: TYYOJ_JWT_SECRET is empty", file=sys.stderr)
    sys.exit(1)
if not (kv.get("TYYOJ_BRIDGE_SECRET") or kv.get("TYYOJ_BRIDGE_AUTH_KEY")):
    print("ERROR: TYYOJ_BRIDGE_SECRET is empty", file=sys.stderr)
    sys.exit(1)
if not (kv.get("TYYOJ_OWNER_PASSWORD") or kv.get("INITIAL_OWNER_PASSWORD")):
    print("ERROR: TYYOJ_OWNER_PASSWORD is empty", file=sys.stderr)
    sys.exit(1)
for bad in ("change_me", "tyyoj_prod_password", "REPLACE_ME"):
    if any(bad in v for v in kv.values()):
        print(f"ERROR: placeholder '{bad}' detected in {sys.argv[1]}", file=sys.stderr)
        sys.exit(1)
if not re.fullmatch(r"\d{2,5}", kv["TYYOJ_HTTP_PORT"]):
    print("ERROR: TYYOJ_HTTP_PORT must be a numeric TCP port", file=sys.stderr)
    sys.exit(1)
PYEOF
}

configure_prebuilt_autostart() {
  local target_dir="$1"
  local uid unit_dir unit_file compose_bin
  uid="$(id -u)"
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/${uid}}"
  unit_dir="${HOME}/.config/systemd/user"
  unit_file="${unit_dir}/tyyoj-stack.service"
  compose_bin="$(command -v podman-compose || echo "/usr/bin/env podman compose")"
  mkdir -p -- "$unit_dir"

  cat >"$unit_file" <<EOF
[Unit]
Description=Toi Yêu Yuri Online Judge (TYYOJ Prebuilt Stack)
Wants=podman.socket
After=podman.socket default.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=${target_dir}
Environment=PATH=%h/.local/bin:%h/.local/share/tyyoj-compose-venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/usr/bin/env bash -lc 'cd "${target_dir}" && ${compose_bin} -f podman-compose.prebuilt.yml --env-file .env.production up -d'
ExecStop=/usr/bin/env bash -lc 'cd "${target_dir}" && ${compose_bin} -f podman-compose.prebuilt.yml --env-file .env.production down --timeout 30'
TimeoutStartSec=300

[Install]
WantedBy=default.target
EOF

  if command -v systemctl >/dev/null 2>&1 && systemctl --user list-units >/dev/null 2>&1; then
    systemctl --user daemon-reload
    systemctl --user enable tyyoj-stack.service >/dev/null 2>&1 || true
    echo "[ok] Installed systemd user service: ${unit_file}"
  else
    echo "[warn] systemd user session unavailable; unit written to ${unit_file}" >&2
  fi

  if command -v loginctl >/dev/null 2>&1; then
    if loginctl enable-linger "$USER" >/dev/null 2>&1; then
      echo "[ok] Enabled systemd linger for ${USER}"
    else
      echo "[warn] Could not enable linger automatically; run: sudo loginctl enable-linger ${USER}" >&2
    fi
  fi
}

main() {
echo "================================================================"
echo "  Toi Yêu Yuri Online Judge (TYYOJ) — All-in-One HTTPS Installer"
echo "================================================================"

if [[ "$HAS_TTY" -eq 1 ]]; then
  if [[ "$MODE_EXPLICIT" -eq 0 ]]; then
    prompt_tty "Install mode (prebuilt = GHCR Rust + local npm, source = build Rust)" "$MODE" MODE
    case "$MODE" in
      prebuilt|source) ;;
      *) echo "ERROR: Invalid mode '$MODE'" >&2; exit 2 ;;
    esac
  fi
  if [[ "$DIR_EXPLICIT" -eq 0 ]]; then
    prompt_tty "Target installation directory" "$INSTALL_DIR" INSTALL_DIR
  fi
  if [[ "$DOMAIN_EXPLICIT" -eq 0 ]]; then
    prompt_tty "Public domain (e.g. oj.example.com, leave empty for 127.0.0.1)" "$PUBLIC_DOMAIN" PUBLIC_DOMAIN
  fi
  if [[ "$PORT_EXPLICIT" -eq 0 ]]; then
    prompt_tty "Host HTTP port" "$HTTP_PORT" HTTP_PORT
  fi
  if [[ "$TAG_EXPLICIT" -eq 0 && "$MODE" == "prebuilt" ]]; then
    prompt_tty "Prebuilt Rust release tag" "$IMAGE_TAG" IMAGE_TAG
  fi
fi

INSTALL_DIR="$(python3 -c 'import os,sys; print(os.path.abspath(os.path.expanduser(sys.argv[1])))' "$INSTALL_DIR" 2>/dev/null || echo "$INSTALL_DIR")"
mkdir -p -- "$INSTALL_DIR"

ensure_dependencies
check_rootless_podman_env

export TYYOJ_HTTP_PORT="$HTTP_PORT"
export TYYOJ_BRIDGE_PORT="$BRIDGE_PORT"
export TYYOJ_PUBLIC_DOMAIN="$PUBLIC_DOMAIN"
export TYYOJ_IMAGE_TAG="$IMAGE_TAG"

if [[ "$MODE" == "prebuilt" ]]; then
  echo "[2/6] Fetching lightweight Product repository via HTTPS into ${INSTALL_DIR}..."
  if [[ -d "${INSTALL_DIR}/.git" ]]; then
    git -C "$INSTALL_DIR" fetch --depth 1 origin main
    git -C "$INSTALL_DIR" pull --ff-only origin main || true
  elif [[ -z "$(ls -A "$INSTALL_DIR" 2>/dev/null)" ]]; then
    git clone --depth 1 "https://github.com/${ORG_SLUG}/tyyoj.git" "$INSTALL_DIR"
  else
    git -C "$INSTALL_DIR" init -b main
    git -C "$INSTALL_DIR" remote add origin "https://github.com/${ORG_SLUG}/tyyoj.git"
    git -C "$INSTALL_DIR" fetch --depth 1 origin main
    git -C "$INSTALL_DIR" checkout -f main
  fi

  echo "[3/6] Fetching frontend/Node/docs sources & preparing .env.production..."
  (cd "$INSTALL_DIR" && bash ./scripts/install_prebuilt.sh --non-interactive --no-deploy </dev/null)
  ENV_FILE="${INSTALL_DIR}/.env.production"
else
  echo "[2/6] Fetching full source repositories via HTTPS into ${INSTALL_DIR}..."
  SOURCE_REPOS=(tyyoj-src tyyoj-shared tyyoj-backend tyyoj-judge tyyoj-realtime tyyoj-frontend tyyoj-media tyyoj-docs-src tyyoj-infra)
  for repo in "${SOURCE_REPOS[@]}"; do
    target="${INSTALL_DIR}/${repo}"
    url="https://github.com/${ORG_SLUG}/${repo}.git"
    if [[ -d "${target}/.git" ]]; then
      git -C "$target" fetch --depth 1 origin main
      git -C "$target" pull --ff-only origin main || true
    else
      git clone --depth 1 "$url" "$target"
    fi
  done

  echo "[3/6] Preparing ${INSTALL_DIR}/tyyoj-infra/.env.production..."
  ENV_FILE="${INSTALL_DIR}/tyyoj-infra/.env.production"
  if [[ ! -f "$ENV_FILE" ]]; then
    write_secrets_into_env "${INSTALL_DIR}/tyyoj-infra/.env.production.example" "$ENV_FILE"
  fi
fi

if [[ "$NO_EDIT" -eq 0 && "$HAS_TTY" -eq 1 ]]; then
  EDITOR_CMD="${EDITOR:-nano}"
  command -v "$EDITOR_CMD" >/dev/null 2>&1 || EDITOR_CMD="vi"
  while true; do
    echo "Opening ${ENV_FILE} in ${EDITOR_CMD} — save & exit when ready." >/dev/tty
    "$EDITOR_CMD" "$ENV_FILE" </dev/tty >/dev/tty
    if validate_env_file "$ENV_FILE"; then
      break
    fi
    prompt_tty "Configuration validation failed. Re-open ${EDITOR_CMD}? (y/n)" "y" retry_edit
    if [[ "${retry_edit,,}" != "y" ]]; then
      echo "ERROR: Invalid ${ENV_FILE}; aborting." >&2
      exit 1
    fi
  done
else
  validate_env_file "$ENV_FILE"
fi

echo "[4/6] Deploying TYYOJ (${MODE} mode)..."
if [[ "$MODE" == "prebuilt" ]]; then
  (cd "$INSTALL_DIR" && bash ./scripts/deploy_prebuilt.sh </dev/null)
else
  (cd "$INSTALL_DIR/tyyoj-infra" && bash ./scripts/deploy_prod_port7729.sh </dev/null)
fi

echo "Verifying HTTP health at http://127.0.0.1:${HTTP_PORT}/api/v2/health..."
health_ok=0
for _ in $(seq 1 45); do
  if curl -fsS "http://127.0.0.1:${HTTP_PORT}/api/v2/health" | grep -q '"status":"ok"'; then
    health_ok=1
    break
  fi
  sleep 2
done
if [[ "$health_ok" -ne 1 ]]; then
  echo "ERROR: TYYOJ health endpoint did not become ready on port ${HTTP_PORT}." >&2
  exit 1
fi

if [[ "$NO_AUTOSTART" -eq 0 ]]; then
  echo "[5/6] Configuring systemd --user auto-startup..."
  if [[ "$MODE" == "prebuilt" ]]; then
    configure_prebuilt_autostart "$INSTALL_DIR"
  else
    bash "${INSTALL_DIR}/tyyoj-infra/scripts/install_autostart.sh" --user --mode prod --root-dir "$INSTALL_DIR" || true
  fi
else
  echo "[5/6] Skipping systemd auto-startup (--no-autostart)."
fi

eval "$(python3 - "$ENV_FILE" <<'PYEOF'
import pathlib, re, shlex, sys
for line in pathlib.Path(sys.argv[1]).read_text().splitlines():
    s = line.strip()
    if not s or s.startswith("#") or "=" not in s:
        continue
    k, v = s.split("=", 1)
    k = k.strip()
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", k):
        continue
    v = v.strip()
    if len(v) >= 2 and ((v[0] == '"' and v[-1] == '"') or (v[0] == "'" and v[-1] == "'")):
        v = v[1:-1]
    print(f"export {k}={shlex.quote(v)}")
PYEOF
)"

echo "[6/6] TYYOJ deployment complete!"
echo "----------------------------------------------------------------"
echo "  Mode            : ${MODE}"
echo "  Install Dir     : ${INSTALL_DIR}"
echo "  Local URL       : http://127.0.0.1:${TYYOJ_HTTP_PORT:-$HTTP_PORT}/"
echo "  Public Base URL : ${TYYOJ_PUBLIC_BASE_URL:-http://127.0.0.1:${HTTP_PORT}}"
echo "  Docs Portal     : http://127.0.0.1:${TYYOJ_HTTP_PORT:-$HTTP_PORT}/docs/"
echo "  Env Config File : ${ENV_FILE} (chmod 600)"
echo "  Owner Username  : ${TYYOJ_OWNER_USERNAME:-owner} (password saved inside .env.production)"
echo "  Daily Backups   : $(printf '%02d:%02d' "${TYYOJ_BACKUP_SCHEDULE_HOUR:-3}" "${TYYOJ_BACKUP_SCHEDULE_MINUTE:-0}") ${TZ:-Asia/Ho_Chi_Minh} -> ${TYYOJ_BACKUP_HOST_DIR:-$HOME/backups/tyyoj}"
echo "----------------------------------------------------------------"
}

main "$@"
