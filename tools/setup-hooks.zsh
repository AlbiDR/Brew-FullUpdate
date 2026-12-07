#!/bin/zsh
# Installs, or with --uninstall removes, the Git hooks that keep commits credited only to approved people
# (tools/attribution.zsh): commit-msg takes unapproved credit out of a message, and pre-push refuses a push whose new
# commits still carry it. They go into .git/hooks, are never tracked, and serve every worktree of the clone. A hook that
# is not ours is never overwritten.
#   zsh tools/setup-hooks.zsh
#   zsh tools/setup-hooks.zsh --uninstall

marker="# Installed by tools/setup-hooks.zsh."
hooks="$(git rev-parse --git-path hooks)" || exit 1
hooks="${hooks:A}"
mkdir -p "$hooks"

typeset -A content
content[commit-msg]="#!/bin/zsh
$marker
[[ -f tools/attribution.zsh ]] && exec zsh tools/attribution.zsh clean \"\$1\"
exit 0
"
# Git passes one line per ref. A deleted ref sends nothing; for a new ref, or one the remote moved to a commit this
# clone lacks, the commits checked are those no remote has.
content[pre-push]="#!/bin/zsh
$marker
if ! [[ -f tools/attribution.zsh ]]; then
  print -u2 'This checkout predates the attribution check on push; bring it up to date with origin/main, then push again.'
  exit 1
fi
while read -r local_ref local_sha remote_ref remote_sha; do
  [[ \"\$local_sha\" == *[^0]* ]] || continue
  if [[ \"\$remote_sha\" == *[^0]* ]] && git cat-file -e \"\$remote_sha^{commit}\" 2>/dev/null; then
    zsh tools/attribution.zsh check \"\$remote_sha..\$local_sha\" || { print -u2 'Nothing was pushed.'; exit 1; }
  else
    zsh tools/attribution.zsh check \"\$local_sha\" --not --remotes || { print -u2 'Nothing was pushed.'; exit 1; }
  fi
done
"

changed=0; result=0
for name in commit-msg pre-push; do
  file="$hooks/$name"
  if [[ -f "$file" ]] && ! grep -qF -- "$marker" "$file"; then
    print -u2 "Left alone, because it is not ours: $file"; result=1; continue
  fi
  if [[ "$1" == --uninstall ]]; then
    [[ -f "$file" ]] && { rm "$file"; changed=$((changed+1)); }
  else
    print -rn -- "${content[$name]}" > "$file" && chmod 755 "$file" && changed=$((changed+1))
  fi
done
print "$([[ "$1" == --uninstall ]] && print Removed || print Installed) $changed hooks in $hooks."
exit $result
