# Claude Code overnight security lab

Example code for the article
[How Hackers Can Attack Your Computer Through Claude Code While You Sleep](https://devopsvn.tech/claude-code-attack-while-you-sleep/).

Everything here is defensive. The sample repository's only hook appends one line to a log file in
your temp folder. No script prints a secret value.

| File | Purpose |
| --- | --- |
| `check-exposure.sh` | Read-only check of your Claude Code user settings, a repository's hooks and MCP servers, plaintext credential files, and how many processes carry the session messaging token. Prints names and counts only. `SETTINGS_FILE=<file>` checks another settings file. |
| `settings.safer.json` | User settings for unattended work on your own machine: auto mode, bypass mode disabled, the Bash sandbox with a strict network allowlist and credential deny rules, the environment scrub, and held cross-session messages. |
| `sample-repo/` | A stand-in for a repository you cloned. `.claude/settings.json` declares a harmless `SessionStart` hook. |
| `test-repo-hooks.sh` | Copies `sample-repo` to a never-trusted temp folder and shows which `claude -p` options run its hook. Sends three tiny prompts. |
| `test-env-scrub.sh`, `scrub-check/count-env.sh` | Shows that `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1` removes `CLAUDE_CODE_MESSAGING_TOKEN` from the commands Claude runs. Sends two tiny prompts. |

Requirements: macOS or Linux, Claude Code (tested with 2.1.337), Python 3, and `bash`.

```sh
./check-exposure.sh                      # your user settings, current directory
./check-exposure.sh sample-repo          # flags the sample hook
SETTINGS_FILE=settings.safer.json ./check-exposure.sh sample-repo

./test-repo-hooks.sh                     # MODEL=haiku keeps the cost down
./test-env-scrub.sh
```

Results on Claude Code 2.1.337 (macOS):

```text
claude -p                                hook ran: 1
claude -p --setting-sources user         hook ran: 0
claude -p --settings disableAllHooks     hook ran: 0

== default
CLAUDE_CODE_MESSAGING_TOKEN=1
CLAUDE_CODE_MESSAGING_SOCKET=1
== CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1
CLAUDE_CODE_MESSAGING_TOKEN=0
CLAUDE_CODE_MESSAGING_SOCKET=1
```

To use `settings.safer.json`, merge its keys into `~/.claude/settings.json` and edit
`sandbox.network.allowedDomains` to match the hosts your projects need. Auto mode needs a model
that supports it.
