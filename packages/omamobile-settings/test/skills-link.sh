#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-skills-link: links packaged skills into each agent directory, never overwrites
# a user's own folder or external symlink of the same name, removes stale internal links,
# and handles an empty skills directory safely.
set -euo pipefail
here=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
linker=$here/bin/omamobile-skills-link
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
n=0
ok() { n=$((n + 1)); echo "ok $n - $1"; }
no() { echo "not ok - $1" >&2; exit 1; }

skills=$t/share/skills
home=$t/home
mkdir -p "$skills/mobile-os-feedback" "$skills/omamobile-settings" "$skills/omamobile-phone"
printf 'feedback\n' >"$skills/mobile-os-feedback/SKILL.md"
printf 'settings\n' >"$skills/omamobile-settings/SKILL.md"
printf 'phone\n' >"$skills/omamobile-phone/SKILL.md"

# User overrides: a real directory in .agents, an external symlink in .claude, a plain file in .codex
mkdir -p "$home/.agents/skills/omamobile-phone" "$home/.claude/skills" "$home/.codex/skills" "$t/user-skill"
printf 'user dir\n' >"$home/.agents/skills/omamobile-phone/SKILL.md"
printf 'user ext\n' >"$t/user-skill/SKILL.md"
ln -s "$t/user-skill" "$home/.claude/skills/omamobile-settings"
printf 'user file\n' >"$home/.codex/skills/mobile-os-feedback"
# Stale internal symlink pointing into $skills
ln -s "$skills/removed-skill" "$home/.claude/skills/removed-skill"
# User symlink to a removed external skill must stay
ln -s "$t/nonexistent-user-skill" "$home/.agents/skills/keep-dangling"

HOME="$home" OMAMOBILE_SKILLS_DIR="$skills" "$linker"

[[ ! -L $home/.agents/skills/omamobile-phone && $(cat "$home/.agents/skills/omamobile-phone/SKILL.md") == "user dir" ]] || no "user dir overwritten"
ok "user directory of the same name wins"
[[ $(readlink "$home/.claude/skills/omamobile-settings") == "$t/user-skill" ]] || no "user external symlink overwritten"
ok "user external symlink of the same name wins"
[[ -f $home/.codex/skills/mobile-os-feedback && ! -L $home/.codex/skills/mobile-os-feedback ]] || no "user file overwritten"
ok "user plain file of the same name wins"
[[ ! -L $home/.claude/skills/removed-skill ]] || no "stale internal symlink not removed"
ok "stale link into packaged skills directory is removed"
[[ -L $home/.agents/skills/keep-dangling ]] || no "user dangling external symlink was removed"
ok "user dangling external symlink is preserved"
[[ $(readlink "$home/.agents/skills/omamobile-settings") == "$skills/omamobile-settings" ]] || no "missing link"
[[ $(readlink "$home/.codex/skills/omamobile-phone") == "$skills/omamobile-phone" ]] || no "missing link"
[[ $(readlink "$home/.claude/skills/mobile-os-feedback") == "$skills/mobile-os-feedback" ]] || no "missing link"
ok "non-overridden packaged skills are linked into all agent directories"

# Idempotent rerun and empty skills dir
HOME="$home" OMAMOBILE_SKILLS_DIR="$skills" "$linker"
ok "re-running is idempotent"

empty=$t/empty-skills; h2=$t/home2
mkdir -p "$empty" "$h2"
HOME="$h2" OMAMOBILE_SKILLS_DIR="$empty" "$linker"
[[ -z $(ls -A "$h2/.agents/skills") ]] || no "empty skills dir created bogus entry"
ok "empty skills directory creates no broken links"

echo "1..$n"
