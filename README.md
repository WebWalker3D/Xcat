# xcat — Copy exactly what your AI assistant needs

Copy lines of code, a directory of source files, or a Git patch straight to the
clipboard. Paste into ChatGPT, Claude, a code review, or a bug report. Xcat runs
locally in Bash and sends no clipboard content to an AI service.

```bash
xcat --markdown -L 120:180 app.py
xcat --recursive --gitignore --types=py,rs --markdown --tokens src/
xcat --diff --redact --markdown
docker logs mycontainer 2>&1 | tail -100 | xcat --redact
```

![Xcat terminal demo showing a fenced snippet, a directory and a patch](docs/demo.gif)

The demo uses `--tee` to show what gets copied. Omit it to keep code out of
terminal scrollback. Flags go **before** paths.

## Context options

| Option | Behavior |
| --- | --- |
| `--markdown` | Fence each source separately. Detect common languages by extension, use text for unknown files and stdin, and lengthen fences for embedded backticks. |
| `--recursive` | Descend into visible subdirectories. Combine with `--types=py,rs` to narrow the selection. |
| `--gitignore` | Apply Git's ignore rules during directory scans, including nested rules and exclusions, even for tracked files. Requires Git and a working tree. |
| `--tokens` | Print a rough estimate to stderr, including with `-q`. Counts final clipboard bytes divided by four, rounded up. This can vary substantially from a model tokenizer. |
| `--redact` | Use Python 3 to mask common credential assignments, authorization headers, provider tokens, HTTP URL passwords and PEM private keys before compression, preview, tee and copying. |
| `--diff` | Copy unstaged Git changes. Add `--staged` for the index. Optional paths restrict the diff, e.g. `xcat --diff --staged --markdown src/`. |

Directory scans skip dotfiles by default. Recursive and Git-aware scans skip
symlinks inside the scanned directory. Explicit file arguments bypass directory
filters. Git diff excludes untracked files and cannot be combined with line
ranges, directory filters or recursion. An empty diff leaves the clipboard alone.

**Review before sharing.** Redaction is best effort. It can mask the rest of an
assignment line, change syntax or miss secrets, especially split values, partial
keys and unfamiliar formats. File selection and line ranges happen first.
Preview runs **after** copying. Clipboard history may retain what you copy.
Git ignore rules alone cannot guarantee a safe paste.

## ✨ Features

- 📋 **Copy to clipboard** from:
  - A file  
  - Several files at once (each prefixed with its path)  
  - Standard input (pipes) — omit the argument or pass `-`  
  - All regular files in a directory (non-recursive by default)
- 🔢 **Optional line ranges**:
  - `-s START` / `-e END` (1-based, inclusive)  
  - `-L START:END` shorthand (either side can be omitted)
- 🖥️ **Auto-detects clipboard backend**:
  - `xclip` (X11)
  - `wl-copy` / `wl-clipboard` (Wayland)
  - `pbcopy` (macOS)
  - `clip.exe` (WSL)
- 📦 **Optional install** of clipboard tools with `--install` using:
  - `apt-get`, `dnf`, `yum`, `pacman`, `zypper`, or `brew`
  - (opt-in only — xcat never runs `sudo` unless you ask it to)
- 🧱 **Directory mode**:
  - Non-recursive by default  
  - Concatenates all regular text files  
  - Supports `--types=ext1,ext2` filters  
  - Prefixes each chunk with its full path
- 🧠 **Advanced options**:
  - `--preview` — syntax-highlight preview (with `bat` or `batcat`)  
  - `--verify` — show clipboard contents after copy  
  - `--compress` — gzip + base64 encode payloads before copying  
  - `--tee` — print and copy simultaneously  
  - `--backend=NAME` — override autodetection  
  - `--list-backends` — show available backends  
  - `--check-update` — check GitHub for a newer version  
  - `--update` — pull the latest xcat and replace this file in place  
  - `--quiet` / `--verbose` — control output  
  - `--version` — print version info  
- 🛡️ **Safety features**:
  - Detects and refuses binary input  
  - Validates numeric options  
  - Uses `set -euo pipefail`  
  - Clear, colored messages for feedback
- 🧮 **Integrity & info**:
  - Shows SHA-1 checksum of copied payload  
  - Reports compression and line range info

---

## ⚙️ Requirements

- **Bash ≥ 4.0**
- One of the following clipboard utilities:
  - **Linux / BSD:** `xclip` (X11) or `wl-clipboard` (Wayland)
  - **macOS:** `pbcopy`
  - **WSL:** `clip.exe`

If none are available, `xcat` prints manual install instructions. Pass
`--install` to let it install `xclip` or `wl-clipboard` for you via your system
package manager (this runs `sudo`).

---

## 🧩 Installation

For the latest source, including these context options, install without sudo
with Git and Make. Ensure `~/.local/bin` is on your PATH.

```bash
git clone https://github.com/WebWalker3D/Xcat.git
cd Xcat
make install
```

Alternatively, on Debian or Ubuntu, build a local package from the checkout
with `make deb` (requires dpkg-deb), then install it with
`sudo apt install ./webwalker3d-xcat_1.3.0_all.deb`. Rebuild and reinstall for
updates to package-managed installations. For a single-file installation
without Make, run `install -Dm755 xcat "$HOME/.local/bin/xcat"` on Linux.

Verify it’s working:

```bash
xcat -h
```

You should see the usage help.

---

## 💡 Usage

### **Synopsis**

```bash
xcat [OPTIONS] [FILE]
```

* If `FILE` is omitted, `xcat` reads from **stdin**.
* If `FILE` is a **directory**, it:

  * Concatenates all regular text files (non-recursively by default)
  * Optionally filters by extension via `--types=`
  * Prefixes each section with its full path
  * Sends the combined output to your clipboard

---

### **Options**

| Option              | Description                                                  |
| :------------------ | :----------------------------------------------------------- |
| `-s START`          | 1-based start line (inclusive)                               |
| `-e END`            | 1-based end line (inclusive)                                 |
| `-L A:B`            | Shorthand line range (`-L 10:20`, `-L 15:`, `-L :50`)        |
| `-p`, `--preview`   | Show syntax-highlighted preview (requires `bat` or `batcat`) |
| `--verify`          | Print first 10 lines of clipboard after copying              |
| `--compress`        | gzip + base64 encode payload before copying                  |
| `--tee`             | Print output to stdout and clipboard simultaneously          |
| `--install`         | Allow xcat to install a backend if none is found (runs `sudo`)|
| `--backend=NAME`    | Force backend (`xclip`, `wl-copy`, `pbcopy`, `clip.exe`)     |
| `--types=ext1,ext2` | Limit directory mode to specific file types                  |
| `--check-update`    | Check GitHub for a newer version and report (no changes)      |
| `--update`          | Download the latest xcat and replace this file in place       |
| `--list-backends`   | Show available clipboard backends and exit                   |
| `-q`, `--quiet`     | Suppress non-error output                                    |
| `-v`, `--verbose`   | Show backend and diagnostic info                             |
| `-V`, `--version`   | Print version info and exit                                  |
| `-h`, `--help`      | Show usage help and exit                                     |

Numeric options are validated; `START` and `END` must be positive integers (≥ 1), and `END` cannot be less than `START`.

> **Note:** options must come *before* the file argument(s) — `xcat --verify file`, not `xcat file --verify`. Use `--` to end options for files whose names start with a dash (`xcat -- -notes.txt`). Among several inputs, `-` stands for stdin (`grep ERR app.log | xcat - config.yml`). Line ranges apply only to a single file or stdin, not to directories or multiple files.

---

## 🧪 Examples

### Copy a whole file

```bash
xcat ~/.bashrc
```

### Copy several files at once

```bash
xcat main.c util.c util.h    # each section prefixed with its path
```

### Copy specific line ranges

```bash
xcat -s 10 -e 30 app.log
xcat -L 15: app.log
xcat -L :50 app.log
```

### Copy from stdin (e.g. pipeline)

```bash
grep ERROR app.log | xcat -L :50
kubectl get pods -A | xcat
```

### Copy all text files in a directory

```bash
xcat /etc/apache2/sites-available/
```

Filter by extension:

```bash
xcat /etc --types=conf,service
```

### Use preview and verify modes

```bash
xcat -p --verify app.log
```

### Compress output before copying

```bash
xcat --compress large.txt
```

### Override clipboard backend

```bash
xcat --backend=wl-copy myfile.txt
```

### Tee output to both clipboard and stdout

```bash
xcat --tee script.sh | wc -l
```

### List available backends

```bash
xcat --list-backends
```

---

## 🧠 Clipboard Detection & Auto-Install

`xcat` picks the backend that matches the session it is running in:

1. **macOS:** `pbcopy` (even if XQuartz is running)
2. **Wayland** (`WAYLAND_DISPLAY` set): `wl-copy`
3. **X11** (`DISPLAY` set): `xclip -selection clipboard`
4. `pbcopy`, then `clip.exe` (WSL)

`xclip` and `wl-copy` are never auto-selected without a display to talk to (for
example over a plain SSH login); `xcat` says so instead of failing with a raw
error. `--backend=NAME` skips these checks and uses the tool you name.

If nothing usable is found, `xcat` prints clear manual install instructions and exits.

On WSL, text is handed to `clip.exe` as UTF-16 (via `iconv`), so accented
characters, emoji and other non-ASCII text paste correctly. `--verify` reads the
clipboard back through `powershell.exe` when it is available.

If you pass `--install`, it will instead try to install a backend for you:

* Detects **Wayland** vs **X11**
* Installs the matching tool via your package manager (runs `sudo`):

  * `wl-clipboard` (for Wayland)
  * `xclip` (for X11)
* Supported managers: `apt-get`, `dnf`, `yum`, `pacman`, `zypper`, `brew`

Without `--install`, `xcat` never runs `sudo` or touches your package manager.

---

## 🚪 Exit Codes

| Code | Meaning                                                     |
| :--: | :---------------------------------------------------------- |
|  `0` | Success                                                     |
|  `1` | Runtime failure (e.g. file not found, no clipboard backend) |
|  `2` | Invalid usage (bad options, non-numeric values, etc.)       |

---

## 🧩 Version & Integrity Info

Each successful copy displays:

* SHA-1 checksum of the payload
* Optional compression and range info
* Active clipboard backend (in verbose mode)

---

## 💬 Notes & Tips

* Works beautifully with `grep`, `rg`, `sed`, `awk`, etc.
* Great over SSH with X11 forwarding or WSL clipboard bridges. (Original use case was copying text files over SSH)
* Safe with binary detection — won’t copy executables accidentally.
* Directory mode + `--types` is handy for aggregating config files.
* Combine with `fzf` or `bat` for interactive snippet sharing.
* Designed to be portable, predictable, and copy-ready anywhere.

---

## 🔄 Staying up to date

`xcat` can update itself from GitHub:

```bash
xcat --check-update   # report whether a newer version exists (makes no changes)
xcat --update         # download the latest xcat and replace this file in place
```

Updates come only from the **latest published GitHub release**, never from the
`main` branch. `--update` downloads that release's `xcat` and installs it only if
it matches the `xcat.sha256` published with the release; a missing or wrong
checksum aborts the update and leaves your copy untouched.

`--update` preserves the executable bit and does an atomic replace. If the
installed file lives in a root-owned location (e.g. `/usr/local/bin`), it
re-runs the final move with `sudo`, prompting for your password.

In addition, a **passive check** runs automatically at most once every 24 hours,
but only on an interactive terminal, and only ever prints a one-line notice when
a newer version is available:

```
xcat: a newer version (1.1.0) is available — run 'xcat --update' (current: 1.0.0).
```

It is time-limited (a few seconds at most, so a dead network can't hang a
copy), never runs in scripts/pipes (stderr must be a TTY), and fails silently
when offline. Disable it entirely with:

```bash
export XCAT_NO_UPDATE_CHECK=1
```

Detection is by the `VERSION` string of the latest release. Point updates at a
fork or mirror with `XCAT_UPDATE_BASE` — a URL to a directory serving `xcat` and
`xcat.sha256` (default:
`https://github.com/WebWalker3D/Xcat/releases/latest/download`).

### Publishing a release

Bump `VERSION` in `xcat`, commit, then push a matching tag:

```bash
git tag v1.3.0 && git push origin v1.3.0
```

The `Release` workflow runs the tests, checks the tag matches `VERSION`, and
publishes a GitHub release with `xcat` and `xcat.sha256` attached.

---

## 🧪 Testing & Development

The test suite is hermetic — it stubs a fake clipboard backend on `PATH`, so it
needs no display or real clipboard:

```bash
./tests/run.sh
```

Static analysis:

```bash
shellcheck -S warning xcat tests/run.sh
```

Both run automatically in CI (see `.github/workflows/ci.yml`).

---

## 🧾 License

**MIT License**
© 2025 Blaine Bouvier (@WebWalker3D)
See [`LICENSE`](LICENSE) for full text.
