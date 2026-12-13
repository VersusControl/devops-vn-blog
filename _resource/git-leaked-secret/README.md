# Leaked secret in Git lab

Example code for the article
[Deleting a Leaked Secret from Git Doesn't Remove It](https://devopsvn.tech/git-leaked-secret-history/).

Everything runs inside one Docker container. `/lab/remote.git` plays the role of GitHub, and the
"API key" is fake: it only looks real enough for gitleaks' generic rule to flag it.

| File | Purpose |
| --- | --- |
| `Dockerfile` | Alpine 3.22 with Git, git-filter-repo, and gitleaks 8.30.1 (copied from the official gitleaks image). |
| `start.sh` / `stop.sh` | Build the image and start or remove the lab container. |
| `run.sh <NN>` | Run one step inside the container. |
| `steps/01-leak.sh` | Commit a config file with a key and push it. |
| `steps/02-teammate.sh` | A teammate clones the repository. |
| `steps/03-delete.sh` | Delete the key, commit, push; `git grep` finds nothing. |
| `steps/04-find.sh` | `git log -S` and `git show` still find and print the key. |
| `steps/05-scan.sh` | `gitleaks dir` (current files) finds nothing; `gitleaks git` (history) finds it. |
| `steps/06-rewrite.sh` | Rewrite history with `git filter-repo --replace-text` on a mirror clone and force-push. |
| `steps/07-after.sh` | A fresh clone is clean; the teammate's old clone still has the key. |

```sh
./start.sh
for s in 01 02 03 04 05 06 07; do ./run.sh $s; done
./stop.sh
```

Requirements: Docker. Nothing is installed on your machine and nothing talks to a real remote.
