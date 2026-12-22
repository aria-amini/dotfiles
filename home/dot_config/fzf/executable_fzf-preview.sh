#!/usr/bin/env bash
#
# Preview a file or directory in fzf's preview window. Directories list their
# contents, text uses bat, and binary files (images included) show their type.

if [[ $# -ne 1 ]]; then
  >&2 echo "usage: $0 FILENAME[:LINENO][:IGNORED]"
  exit 1
fi

file=${1/#\~\//$HOME/}

center=0
if [[ ! -r $file ]]; then
  if [[ $file =~ ^(.+):([0-9]+)\ *$ ]] && [[ -r ${BASH_REMATCH[1]} ]]; then
    file=${BASH_REMATCH[1]}
    center=${BASH_REMATCH[2]}
  elif [[ $file =~ ^(.+):([0-9]+):[0-9]+\ *$ ]] && [[ -r ${BASH_REMATCH[1]} ]]; then
    file=${BASH_REMATCH[1]}
    center=${BASH_REMATCH[2]}
  fi
fi

type=$(file --brief --dereference --mime -- "$file")

if [[ -d $file ]] || [[ $type =~ directory ]]; then
  ls -A -- "$file"
  exit
fi

if [[ $type =~ =binary ]]; then
  file -- "$file"
  exit
fi

# Sometimes bat is installed as batcat.
if command -v batcat > /dev/null; then
  batname="batcat"
elif command -v bat > /dev/null; then
  batname="bat"
else
  cat "$1"
  exit
fi

${batname} --style="${BAT_STYLE:-numbers}" --color=always --pager=never --highlight-line="${center:-0}" -- "$file"
