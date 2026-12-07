#!/bin/zsh
# Dependency-free tests for tools/attribution.zsh and the hooks tools/setup-hooks.zsh installs. Run: tests/attribution.sh
# Everything happens in temporary repositories; nothing in this clone or on the network is touched.
export LC_ALL=en_US.UTF-8
here="${0:A:h}"
tools="$here/../tools"
pass=0; fail=0
ok()  { print -P "%F{green}PASS%f $1"; pass=$((pass+1)); }
bad() { print -P "%F{red}FAIL%f $1\n     got: $2"; fail=$((fail+1)); }
eq()  { [[ "$2" == "$3" ]] && ok "$1" || bad "$1" "[$2] expected [$3]"; }

for f in attribution.zsh setup-hooks.zsh; do zsh -n "$tools/$f" && ok "syntax: $f" || bad "syntax: $f" "zsh -n failed"; done

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
# A clone with the tools, an approved list of one person and the hooks installed, pushing to a bare remote.
git init -q --bare "$scratch/remote.git"
git init -q "$scratch/clone"
mkdir "$scratch/clone/tools"
cp "$tools/attribution.zsh" "$tools/setup-hooks.zsh" "$scratch/clone/tools/"
print 'Owner <owner@example.test>' > "$scratch/clone/tools/allowed-contributors"
cd "$scratch/clone"
git remote add origin "$scratch/remote.git"
export GIT_AUTHOR_NAME=Owner GIT_AUTHOR_EMAIL=owner@example.test GIT_COMMITTER_NAME=Owner GIT_COMMITTER_EMAIL=owner@example.test
eq "install: two hooks" "$(zsh tools/setup-hooks.zsh)" "Installed 2 hooks in ${scratch:A}/clone/.git/hooks."

# --- the message the commit-msg hook leaves
msg() { print -rn -- "$1" > MSG; zsh tools/attribution.zsh clean MSG 2>/dev/null; cat MSG; }
eq "clean: unapproved co-author out, with its blank line" \
  "$(msg $'Fix it\n\nWhy.\n\nCo-authored-by: Helper <helper@example.test>\n')" $'Fix it\n\nWhy.'
eq "clean: any case, and a line crediting a tool" \
  "$(msg $'Fix it\n\n* Generated with Some Tool\nCO-AUTHORED-BY: Helper <h@example.test>\n')" "Fix it"
eq "clean: approved co-author kept, address in any case" \
  "$(msg $'Fix it\n\nCo-authored-by: Owner <OWNER@example.test>\n')" $'Fix it\n\nCo-authored-by: Owner <OWNER@example.test>'
eq "clean: a sentence about generating something kept" \
  "$(msg $'Show the generated report\n\nThe report is generated on demand.\n')" $'Show the generated report\n\nThe report is generated on demand.'
eq "clean: Git's comment lines kept" \
  "$(msg $'Fix it\n\nCo-authored-by: Helper <h@example.test>\n\n# Please enter the commit message.\n')" $'Fix it\n\n# Please enter the commit message.'

# --- the hooks, through real commits and pushes
git commit -q --allow-empty -m $'First\n\nCo-authored-by: Helper <helper@example.test>'
eq "commit-msg hook: credit taken out" "$(git log -1 --format=%B | sed -e '/^$/d')" "First"
git push -q origin HEAD:refs/heads/main 2>/dev/null && ok "pre-push hook: approved commit sent" || bad "pre-push hook: approved commit sent" "push refused"
sent="$(git --git-dir "$scratch/remote.git" rev-parse main)"
git commit -q --no-verify --allow-empty -m $'Second\n\nGenerated with Some Tool'
out="$(git push -q origin HEAD:refs/heads/main 2>&1)" && bad "pre-push hook: refuses tool credit" "push went through" \
  || { [[ "$out" == *"credits a tool"* ]] && ok "pre-push hook: refuses tool credit" || bad "pre-push hook: refuses tool credit" "$out"; }
eq "pre-push hook: remote left as it was" "$(git --git-dir "$scratch/remote.git" rev-parse main)" "$sent"
git commit -q --amend --allow-empty --no-verify -m "Second, reworded"
git push -q origin HEAD:refs/heads/main 2>/dev/null && ok "pre-push hook: sends once reworded" || bad "pre-push hook: sends once reworded" "push refused"
GIT_AUTHOR_NAME=Helper GIT_AUTHOR_EMAIL=helper@example.test git commit -q --no-verify --allow-empty -m "Third"
out="$(git push -q origin HEAD:refs/heads/main 2>&1)" && bad "pre-push hook: refuses unapproved author" "push went through" \
  || { [[ "$out" == *"author Helper <helper@example.test> is not an approved person"* ]] && ok "pre-push hook: refuses unapproved author" || bad "pre-push hook: refuses unapproved author" "$out"; }

# --- a hook that is not ours
print '#!/bin/sh\necho mine' > .git/hooks/pre-push
zsh tools/setup-hooks.zsh >/dev/null 2>&1 && bad "install: foreign hook" "installer succeeded" || ok "install: foreign hook refused"
eq "install: foreign hook left as it was" "$(cat .git/hooks/pre-push)" $'#!/bin/sh\necho mine'

print "\n$pass passed, $fail failed"
(( fail == 0 ))
