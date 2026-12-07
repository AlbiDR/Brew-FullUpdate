#!/bin/zsh
# Keeps every commit credited only to the people in tools/allowed-contributors. Dependency-free.
#   zsh tools/attribution.zsh clean <message-file>   what the commit-msg hook runs: takes every co-author who is not
#                                                    approved, and every line crediting a tool, out of the message
#   zsh tools/attribution.zsh check [<revisions>]    refuses a commit whose author or co-author is not approved, or
#                                                    whose message credits a tool; every commit when none are given
# Install both as Git hooks with tools/setup-hooks.zsh.

_attr_list="${${(%):-%x}:A:h}/allowed-contributors"

# Whether "name" <email> is on the list. Addresses compare without case.
_attr_approved() {
  local name="$1" email="${2:l}" line
  while IFS= read -r line; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    [[ "$line" =~ '^(.*[^ ]) *<([^>]+)>$' ]] || continue
    [[ "${match[1]}" == "$name" && "${match[2]:l}" == "$email" ]] && return 0
  done < "$_attr_list"
  return 1
}

# Prints "name<TAB>email" for a co-author line, in any case, and fails for any other line.
_attr_co_author() {
  [[ "${1:l}" =~ '^[[:space:]]*co-authored-by:' ]] || return 1
  [[ "$1" =~ ':[[:space:]]*(.*[^[:space:]])[[:space:]]*<([^>]*)>[[:space:]]*$' ]] || return 1
  print -r -- "${match[1]}"$'\t'"${match[2]}"
}

# Whether a line credits a tool with writing the change, such as "Generated with ...", with or without a leading symbol.
_attr_tool_credit() {
  [[ "${1:l}" =~ '^[^a-z0-9]*generated (with|by|using)( |$)' ]]
}

# Whether the policy refuses a line of a commit message.
_attr_refused() {
  local who
  _attr_tool_credit "$1" && return 0
  who="$(_attr_co_author "$1")" || return 1
  ! _attr_approved "${who%%$'\t'*}" "${who#*$'\t'}"
}

# Rewrites a message file without the lines the policy refuses, and without the blank lines that leaves at the end of the
# text. Git's comment lines stay as they are. Says on stderr what it took out.
attr_clean_message() {
  local file="$1" line
  local -a text comments removed
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" == \#* ]]; then
      comments+=("$line")
    elif (( ${#comments} == 0 )) && _attr_refused "$line"; then
      removed+=("$line")
    elif (( ${#comments} == 0 )); then
      text+=("$line")
    else
      comments+=("$line")
    fi
  done < "$file"
  (( ${#removed} == 0 )) && return 0
  while (( ${#text} > 0 )) && [[ -z "${text[-1]// /}" ]]; do text[-1]=(); done
  {
    print -rl -- "${text[@]}"
    (( ${#comments} > 0 )) && { print; print -rl -- "${comments[@]}"; }
  } > "$file"
  print -u2 "Removed from the commit message, as only approved people are credited:"
  print -rlu2 -- "${removed[@]}"
}

# Checks each commit of a range, or of every ref; prints what is wrong and fails when anything is.
attr_check() {
  local sha name email line who problems=0
  local -a shas
  shas=("${(@f)$(git rev-list "${@:---all}")}")
  for sha in "${shas[@]}"; do
    [[ -n "$sha" ]] || continue
    name="$(git show -s --format=%an "$sha")"; email="$(git show -s --format=%ae "$sha")"
    if ! _attr_approved "$name" "$email"; then
      print -ru2 -- "- ${sha:0:7}: author $name <$email> is not an approved person."; problems=1
    fi
    while IFS= read -r line; do
      if _attr_tool_credit "$line"; then
        print -ru2 -- "- ${sha:0:7}: the message credits a tool with writing the change."; problems=1
      elif who="$(_attr_co_author "$line")" && ! _attr_approved "${who%%$'\t'*}" "${who#*$'\t'}"; then
        print -ru2 -- "- ${sha:0:7}: co-author ${who%%$'\t'*} <${who#*$'\t'}> is not an approved person."; problems=1
      fi
    done <<< "$(git show -s --format=%B "$sha")"
  done
  (( problems == 0 )) && { print "Commit attribution passed: every commit credits only approved people."; return 0; }
  print -u2 "Commit attribution failed. Reword each commit named above (git commit --amend for the last one, git rebase for older ones)."
  return 1
}

if [[ "$ZSH_EVAL_CONTEXT" == toplevel ]]; then
  case "$1" in
    clean) attr_clean_message "$2" ;;
    check) shift; attr_check "$@" ;;
    *) print -u2 "Usage: zsh tools/attribution.zsh clean <message-file> | check [<revisions>]"; exit 2 ;;
  esac
fi
