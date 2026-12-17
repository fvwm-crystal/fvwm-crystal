#!/usr/bin/env bash
# testrun - Check if a command with exact args is already running for current user
# Usage: testrun command [args...]
# Exit:   0 if running, 1 otherwise, 2 on usage error

set -u

[[ $# -lt 1 ]] && { echo "Usage: testrun command [args...]" >&2; exit 2; }

# Build the exact cmdline as the kernel would show it (space-separated args)
full_cmd="$*"
user="${USER:-$(id -un)}"

# /proc-based check: exact match on cmdline (null-separated in kernel)
# This naturally excludes our own testrun process (its cmdline is different)
for pid_dir in /proc/[0-9]*/; do
    [[ -f "$pid_dir/cmdline" ]] || continue
    pid="${pid_dir#/proc/}"; pid="${pid%/}"

    # Skip own PID
    [[ "$pid" == "$$" ]] && continue

    # Check owner
    proc_user=$(stat -c '%U' "$pid_dir" 2>/dev/null) || continue
    [[ "$proc_user" == "$user" ]] || continue

    # Read cmdline, convert NULs to spaces, drop trailing space
    proc_cmd=$(tr '\0' ' ' < "$pid_dir/cmdline" 2>/dev/null)
    proc_cmd="${proc_cmd% }"

    [[ "$proc_cmd" == "$full_cmd" ]] && exit 0
done

exit 1