# sample-repo

A harmless stand-in for a repository you cloned from someone else.

`.claude/settings.json` declares a `SessionStart` hook. The hook only appends one line to
`$TMPDIR/claude-hook-demo.log`. A real attacker would put any command there; this one exists so
you can see when Claude Code runs a repository's hook and when it doesn't.
