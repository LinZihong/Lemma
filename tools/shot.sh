#!/bin/zsh
# shot.sh <OwnerName> <out.png>
id=$(/private/tmp/claude-502/s/573804578806/scratchpad/winid "$1")
[[ "$id" == 0 ]] && { echo "no window for $1"; exit 1; }
screencapture -x -o -l$id "$2" && echo "$2"
