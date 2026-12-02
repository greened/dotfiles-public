# dotfiles

A generic, public base of shell, editor, and terminal configuration, designed to
be composed with private **overlay** repos so that machine-specific, personal,
and work settings live outside this repo.

## The idea: a base plus overlays

This repo is a *base* that anyone can use as-is.  On top of it you layer one or
more **overlay** repos — each a small repo with the same tool subdirectories —
and the base discovers and pulls them in automatically.  The set of overlays you
clone on a given machine *is* that machine's configuration; there is no
per-machine editing of the base.

    ~/lib/dotfiles/                  this repo (the public base)
    ~/lib/dotfiles-overlays/<name>/  overlay repos, cloned per machine

The base globs `~/lib/dotfiles-overlays/*/` and pulls in matching files — it never
names a specific overlay, so nothing private appears here:

| Tool  | How the base pulls overlays in                              |
|-------|-------------------------------------------------------------|
| bash  | sources `*/bash/*.sh`                                        |
| emacs | loads `*/emacs/*.el`                                         |
| ssh   | `Include`s `*/ssh/config`                                    |
| tmux  | `source-file`s `*/tmux/*.conf`                              |
| git   | an overlay's `link.sh` adds its git config with `gcoverlays_add` |

An overlay can also deploy files the base globs don't cover (mail, news, gdb, …)
and retire obsolete ones, through its own `link.sh` (see below).

## Example

Suppose you want your generic setup everywhere, your personal identity and mail
on every machine you own, and some settings only on your work laptop.  Create
three overlays:

    ~/lib/dotfiles-overlays/
      personal-config/   # public-ish personal choices: editor style, key maps
      personal-secret/   # identity, email/mail, news — private
      work/              # employer identity and tools — private

- `personal-config/git/gitconfig` is your `~/.gitconfig` entry point: it includes
  the generic base, then the generated `~/.gitconfig.overlays`, then the
  hand-written `~/.gitconfig.local` for settings true of one machine only.
- `personal-secret/git/config` sets your personal name/email; `work/git/config`
  sets your employer email and, because it is applied later, wins on the work
  machine.
- `work/link.sh` might deploy `~/.gdbinit` and a commit template; a home overlay
  might deploy `~/.mbsyncrc` and news files.

Clone only the overlays that apply to a machine — the work overlay stays off your
personal boxes — and everything composes automatically.

## The overlay manifest

Because the base names no overlay, `install.sh` learns *your* overlays from a
private **manifest** — `$DOTFILES_MANIFEST` (default `~/.config/dotfiles/overlays`),
one entry per line:

    # name             url                                              match
    personal-config    git@github.com:you/dotfiles-personal-config.git  always
    personal-secret    git@github.com:you/dotfiles-personal-secret.git  always
    work               git@github.com:you/dotfiles-work.git             *.work.example.com

`match` is `always`, or a shell glob (with `a|b` alternation) tested against the
machine's hostname — so a work overlay lands only on work hosts.  This file lives
outside the public repo, so your overlay names, URLs, and host patterns stay
private.

## Install (fresh machine)

The installer lives in this repo, so fetch it first (and place your manifest).
The steps below clone it as a git-project
[umbrella](https://github.com/greened/git-project-core-plugins/blob/master/docs/umbrella.rst),
with its checkout in `main/`, so install git-project first:

    mkdir -p ~/lib && cd ~/lib
    git dev clone --worktree git@github.com:greened/dotfiles-public.git dotfiles
    ~/lib/dotfiles/main/install.sh

or, in one line:

    curl -fsSL https://raw.githubusercontent.com/greened/dotfiles-public/main/install.sh | bash

`install.sh [host-override]` clones the base, selects the overlays whose `match`
applies to this machine, **suggests an apply order and lets you confirm or reorder
it**, clones each missing one as a git-project umbrella with
`git dev clone --worktree`, and runs the base `link.sh`. The chosen order is recorded in
`~/lib/dotfiles-overlays/.order`. Overlay `link.sh` scripts, the git includes
and `repo-sync` follow it. bash, Emacs, ssh and tmux load in glob order by
overlay name. Matches against the FQDN
by default; pass a hostname to override.  Re-run any time to update.  Finally, if
a Claude-config manifest exists, it bootstraps `~/.claude` too (see **Claude Code
config** below).

Prerequisites: `git`, `git dev` from git-project with its core plugins and a
GitHub SSH key (needed to clone private overlays).
The base clones over SSH, so it needs the key too. An overlay it cannot fetch
just warns and is skipped.

### SSH identity for private overlays

If the SSH key your machine offers for `github.com` authenticates as a *different*
GitHub account than the one that owns your private overlays, the public base still
clones (any authenticated key can read a public repo) but every private overlay
fails with `ERROR: Repository not found.` — GitHub hides a private repo from the
wrong identity, so it reads as "missing" rather than "denied."

Point git at the right key for the run:

    GIT_SSH_COMMAND="ssh -i ~/.ssh/<your-key> -o IdentitiesOnly=yes" \
      ~/lib/dotfiles/install.sh

`IdentitiesOnly=yes` stops ssh from falling back to the wrong agent key.  The key
must already exist on the machine — copy it over before the first install.  To
make it permanent, add a `github.com` block to `~/.ssh/config` with the matching
`IdentityFile`.

## Claude Code config (optional)

The same base-plus-overlays idea extends to your Claude Code config in `~/.claude`
(skills, agents, `CLAUDE.md`). It is **separate from the dotfiles repos** — much of
`~/.claude` is runtime state that should not be versioned — but `install.sh` can
bootstrap it in the same run, so one command sets up a whole machine.

List your Claude repos in a second manifest (`~/.config/dotfiles/claude`, or
`$DOTFILES_CLAUDE_MANIFEST`); `install.sh` scaffolds a commented template on first
run. One entry per line, `name url [link]`:

    # public base first, then private overlays (later entries layer on top)
    claude-public    git@github.com:you/claude-public.git     bin/compose
    skills-personal  git@github.com:you/skills-personal.git    none

Each repo is cloned under `~/.claude/<name>` and its `link` script (default
`bin/relink.sh`; `none` to clone only) symlinks its skills/agents **flat** into
`~/.claude`. Missing/unreachable repos warn and are skipped, like overlays.
In the example, the base's `bin/compose` builds `~/.claude` from every layer its
machine file lists, and clones a missing one whose URL the machine file gives,
so the overlay needs no link step of its own. A link script that is executable runs by its own
interpreter, and any other runs under `bash`.

Name the link script deliberately rather than taking the default: a repo may ship
a wider setup step than `relink.sh`, and pointing at the narrow one silently
installs only part of it. Whatever it does, expect a repo's *per-machine* state
to need a second run once that state exists — a step that wires anything up per
project can do nothing on a machine where no project directories exist yet.

### Public vs. private: repo boundary = trust boundary

This is how genuinely-public skills coexist with work/personal ones **without risk
of leaking the private ones**: split them by *repo*, not by a filter.

- A **public base repo** holds only shareable skills/agents. It is authored public
  and can be published as-is — you never derive it by stripping a private repo
  (which is how secrets escape).
- **Private overlay repo(s)** hold work and personal content and never
  leave their private remotes.
- The link step composes every repo flat into `~/.claude`, so at runtime the tiers
  are one config; on disk they stay in separate repos with separate visibility.

List the public base first and the private overlays after it — same ordering
semantics as the dotfiles overlays. (Migrating an existing single private repo to
this layout is just extracting its public-tier skills into the public repo; the
bootstrap already supports any number of Claude repos.)

## Keeping two machines in step: `repo-sync`

`bin/repo-sync`, linked to `~/.local/bin/repo-sync`, compares the git repos on
this machine with the ones on a second machine and fast-forwards whichever
side is behind. It reaches the second machine only through that machine's
Emacs server socket, and runs its work there as a detached job, so a slow
fetch never blocks that Emacs.

    repo-sync                  # report, and save the plan
    repo-sync -v               # also list branches that need nothing
    repo-sync --apply          # do the AUTO fast-forwards of the last report
    repo-sync --apply --push <repo>:<branch>:<machine>
                               # also do one push you approved

It never resets, stashes, commits or force-pushes, and it never creates a
branch. A branch syncs only if it exists on both machines. Anything that is
not a plain fast-forward (unpushed commits, uncommitted changes, diverged
branches, a different git identity) comes back as a question. The exception is
a fast-forward to origin's tip that touches none of the changed files, which
leaves the changes where they are. The move that follows a push still asks
about any change to a tracked file.

The configuration lives in the overlays, one `repo-sync/repos.list` per
overlay, read in `.order`. It names the socket, the scan roots and how they
map between the machines, and the repos to include. The script's own header
lists every keyword. A clone is matched by its origin URL, so the same repo
can live at different paths on each machine.

`./bin/check.sh` runs its tests against scratch repos.

## Fonts in Emacs

`emacs/lisp/font-setup` sets JetBrains Mono as the default face and pins the
Nerd Font code points to Symbols Nerd Font Mono, on macOS and Linux alike. tmux
runs inside Emacs, so this is what makes the tmux-powerline arrows and icons
line up.

On Debian, install both fonts with apt:

    sudo apt install fonts-jetbrains-mono fonts-nerd-symbols

`fonts-nerd-symbols` is in forky and sid only. On trixie or earlier, on another
Linux and on macOS, Emacs asks once whether to download the symbols font from
the Nerd Fonts release. It checks the archive's sha256 before it installs
anything. To be asked again after a no, delete `~/.emacs.d/font-setup-declined`.
`emacs/lisp/font-setup/README.md` has the details and the options.

## tmux status bar

The tmux plugin tmux-powerline draws the status bar. `tmux/tmux.conf` pins it
to the `v3.2.0` tag through tpm and sets no status formats of its own. `link.sh`
deploys two files into `~/.config/tmux-powerline/`:

- `tmux/tmux-powerline-config.sh` becomes `config.sh`. It is the v3.2.0
  generated config with local edits: the theme name, and the session,
  hostname, date and time formats with their icons.
- `tmux/tmux-powerline-theme.sh` becomes `themes/my-theme.sh`. The name must
  match `TMUX_POWERLINE_THEME` in the config.

The theme puts the session on the left, and the date, time and host on the
right. Each window is a powerline pill. The active window is bright blue and
bold, with a marker before its index and a zoom marker when its pane is
zoomed. A window with activity turns amber, and a window that rang the bell
turns red and shows a bell. `tmux.conf` turns on `monitor-activity` for this.
The segments use only tmux formats and `date`, since the bar redraws every
second. The glyphs need the fonts above.

tpm does not move an existing checkout to a new pin. After a pin change,
remove that plugin's directory under `~/.tmux/plugins/`: `tpm`,
`tmux-sensible` or `tmux-powerline`. Then reload `~/.tmux.conf`, which
clones tpm again if it is gone, and press `prefix I` to install the others.

## Deployment model

`~/.bashrc` and `~/.bash_profile` are written as **real files that source** the
repo, so a hostile reset of `~/.bashrc` cannot corrupt the repo — it only
rewrites the throwaway file.  Every other target is a symlink.  `link.sh` backs
up any pre-existing real file before replacing it, and after a full deploy it
reports any symlink still dangling into the dotfiles tree — that means an overlay
`link.sh` is missing coverage (a bug to fix, not something to silently delete).

## Writing an overlay

An overlay is just a repo with the same tool subdirectories (`bash/`, `emacs/`,
`ssh/`, `tmux/`, `git/`).  Clone it into `~/lib/dotfiles-overlays/<name>/` and it
is live on the next shell. A git-project umbrella there works too. The base
reads its `main/` worktree and ignores the others. Two things to know:

- **Globbed tools** (bash/emacs/ssh/tmux) need nothing extra — just drop a file
  in the matching subdirectory.
- **Everything else** goes in the overlay's own `link.sh`, which the base runs
  after itself.  It receives helpers via `$DOTFILES_LINK_LIB`, so source that:

      #!/usr/bin/env bash
      set -eu
      . "${DOTFILES_LINK_LIB:?run via the base link.sh}"
      OV="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
      link "$OV/mail/mbsyncrc" "$HOME/.mbsyncrc"   # symlink, backs up any existing
      gcoverlays_add "$OV/git/config"              # add to ~/.gitconfig.overlays
      unlink_managed "$HOME/.obsolete-thing"       # retire a link you no longer ship

Whatever an overlay links, it should keep linking (or `unlink_managed`) so that a
reinstall never leaves a dangling link behind.

`link` refuses to write through a symlinked parent directory that leaves `$HOME`
when `$HOME` is not this account's home — a redirected `$HOME` whose `.ssh`
pointed back at the real one once replaced `~/.ssh/config`.  `./link-selftest.sh`
covers that guard; it exercises the predicate and never runs an install against a
fake home.

## Further reading

- [docs/overlays.md](docs/overlays.md): how overlays are picked, what each
  tool reads from them, and what belongs in which one.
- [docs/remote-emacsclient.md](docs/remote-emacsclient.md): editing dev-VM
  files in the laptop's Emacs over a forwarded server socket.
- [docs/commit-gate.md](docs/commit-gate.md): how a human approves an AI
  agent's commits in a guarded clone.
- [docs/emacs-traps.md](docs/emacs-traps.md): Emacs, TRAMP and elpaca traps,
  each with its symptom, cause and fix.
