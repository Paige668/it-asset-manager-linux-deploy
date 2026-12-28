#!/usr/bin/env bash
# Counts refused SSH logins and shows which addresses they came from.
# Usage: sudo scripts/ssh-report.sh [hours]   (default: 24)
set -euo pipefail

hours=${1:-24}

if ! [[ $hours =~ ^[1-9][0-9]*$ ]]; then
  echo "Usage: sudo $0 [hours]" >&2
  exit 2
fi

if [ "$EUID" -ne 0 ]; then
  echo "Run with sudo: only root can read the SSH log." >&2
  exit 1
fi

log=$(journalctl -u ssh --since "$hours hours ago" --no-pager -o cat)

# One refused login can write several lines. Only the line that ends the connection is counted.
refused=$(echo "$log" | grep -E '^(Connection (closed|reset) by|Disconnected from|Disconnecting) (authenticating|invalid) user ' || true)

if [ -z "$refused" ]; then
  echo "No refused SSH logins in the last $hours hour(s)."
  exit 0
fi

count=$(echo "$refused" | wc -l)
echo "Refused SSH logins in the last $hours hour(s): $count"
echo
echo "By address:"
# The address is the last word before "port".
echo "$refused" | awk -F ' port ' '{ n = split($(NF-1), words, " "); print words[n] }' | sort | uniq -c | sort -rn
