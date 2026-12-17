# Toi Yêu Yuri Online Judge (`TYYOJ`) — All-in-One Installer

Single-command installer for **Toi Yêu Yuri Online Judge (`TYYOJ`)** over **HTTPS** (zero SSH keys required).

## Quick Install (Recommended: Prebuilt Rust + Local `npm`)

```bash
curl -fsSL https://raw.githubusercontent.com/toiyeuyuriiiiionlinejudge/tyyoj-installer/main/install.sh | bash
```

What this installs cleanly in one run:
- Verifies & installs missing host dependencies (`git`, `curl`, `podman`, `podman-compose`, `node`, `npm`, `nano`, `zstd`, `python3`, `openssl`, `flock`).
- Clones `toiyeuyuriiiiionlinejudge/tyyoj` over **HTTPS** (no Rust/Cargo toolchain required!).
- Generates `.env.production` (`chmod 600`) with cryptographically random secrets and opens `nano` so you can customize your public domain, ports, branding, SEO settings, feature flags, and backup schedule.
- Pulls prebuilt GHCR Rust images (`tyyoj-backend`, `tyyoj-judge`, `tyyoj-ide-runner`), builds frontend/Node services locally, runs DB migrations & owner seeding, starts all 10 containers, and verifies `/api/v2/health`.
- Registers `systemd --user` auto-start (`tyyoj-stack.service`) and enables user linger cleanly.

## Build Everything From Source

```bash
curl -fsSL https://raw.githubusercontent.com/toiyeuyuriiiiionlinejudge/tyyoj-installer/main/install.sh | bash -s -- --mode source
```

## CLI Options (Non-Interactive / CI / Automation)

| Option | Default | Description |
|---|---|---|
| `--mode prebuilt\|source` | `prebuilt` | Choose Prebuilt Rust GHCR + local `npm` or full source build |
| `--dir <path>` | `$HOME/tyyoj` | Target installation directory |
| `--domain <host>` | `127.0.0.1:<port>` | Public domain (`TYYOJ_PUBLIC_DOMAIN`, e.g. `oj.example.com`) |
| `--port <port>` | `7729` | Host HTTP port (`TYYOJ_HTTP_PORT`) |
| `--bridge-port <port>` | `9999` | Host judge bridge port (`TYYOJ_BRIDGE_PORT`) |
| `--tag <tag>` | `v1.1.0` | GHCR release image tag (`TYYOJ_IMAGE_TAG`) |
| `--no-edit` | off | Skip opening `nano` after generating `.env.production` |
| `--non-interactive` | off | Accept defaults/CLI flags without TTY prompts |
| `--no-autostart` | off | Skip configuring `systemd --user` unit |
| `--skip-deps` | off | Skip package manager checks/installs |

## Cài Đặt Nhanh (Tiếng Việt)

Chạy một dòng duy nhất trên máy chủ Linux mới (Debian/Ubuntu/Fedora/Arch):

```bash
curl -fsSL https://raw.githubusercontent.com/toiyeuyuriiiiionlinejudge/tyyoj-installer/main/install.sh | bash
```

Trình cài đặt hỗ trợ nhập trực tiếp qua `curl ... | bash` nhờ gắn `/dev/tty` cho menu và `nano`, tự động sinh mật khẩu bảo mật trong `.env.production`, cấu hình tự khởi động khi reboot, và kiểm tra trạng thái hoạt động qua `/api/v2/health`.

Xem tài liệu đầy đủ tại:
- **Bản Product Dựng Sẵn:** [`toiyeuyuriiiiionlinejudge/tyyoj-docs`](https://github.com/toiyeuyuriiiiionlinejudge/tyyoj-docs)
- **Build Từ Mã Nguồn:** [`toiyeuyuriiiiionlinejudge/tyyoj-docs-src`](https://github.com/toiyeuyuriiiiionlinejudge/tyyoj-docs-src)
