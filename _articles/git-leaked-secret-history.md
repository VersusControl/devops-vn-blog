---
layout: post
title: "Deleting a Leaked Secret from Git Doesn't Remove It"
subtitle: "Why a deleted key is still in your repository, how anyone can find it with one command, and the order that fixes the leak: rotate the key first, then clean history only if you need to."
date: 2026-12-13
author: Quan Huynh
tags: [git, security, secrets, gitleaks, devsecops]
image: /assets/images/posts/git-leaked-secret-history/cover.svg
---

A developer pushes a config file with an API key in it. Ten minutes later someone spots it in code
review. The developer deletes the line, commits "remove key", pushes, and the review thread closes
with "fixed". The key is still in the repository, and anyone who can read the repository can print
it with one command.

This is how Git is designed to work: it keeps every version of every file. Once you see how a
commit stores your files, the fix becomes clear, and it starts with the key, not with Git.

By the end of this post you will be able to:

- explain why deleting a secret in a new commit doesn't remove it;
- find a secret in a repository's history with `git log` and `gitleaks`;
- fix a leak in the right order: rotate the key first, then decide whether to rewrite history;
- rewrite history with `git filter-repo`, and know which copies a rewrite can't reach;
- stop the next secret before it's committed.

> **Code for this post:** [_resource/git-leaked-secret](https://github.com/VersusControl/devops-vn-blog/tree/main/_resource/git-leaked-secret).
> Everything runs in one Docker container: Git 2.49.1, git-filter-repo, and gitleaks 8.30.1. A
> *bare repository* (a repository that holds only history, with no working files, which is what a
> Git server stores) plays the role of GitHub. The key is fake. All output below is from real runs.

## What Git Keeps When You Delete Something

A *commit* is a snapshot of every file in the project at one moment, plus a pointer to the
commit before it. The chain of commits is the *history*. Each commit has an ID, a hash that Git
computes from the commit's content, usually shown in a short form such as `4c0877d`.

![Two commits in a repository's history. The first, 4c0877d Add payment client, has config.py with the key. The second, 14b2af2 Read payment key from the environment, reads it from os.environ. git clone copies both commits to a teammate's clone, so the copy of the first commit still has the key.](/assets/images/posts/git-leaked-secret-history/git-history-snapshots.svg)

When you delete a line and commit, Git doesn't change the old snapshot. It adds a new snapshot
without the line, on top of the old one.

A notebook is a useful picture. Each commit is a new page. To "delete" something, you write a new
page without it, but every earlier page stays in the notebook. Anyone with a copy of the notebook
can turn back to page one.

A *clone* is a full copy of that notebook, every page included. So once a commit is pushed, every
person and every machine that clones the repository gets the old pages too.

## See It Happen

The lab replays the opening scenario in seven short steps. Start the container first:

```sh
cd _resource/git-leaked-secret
./start.sh
```

**Step 1: the leak.** A developer adds a payment client and a config file with a key, commits
both, and pushes:

```sh
./run.sh 01
```

```python
# config.py
PAYMENT_API_KEY = "dvnlabK7Qk2xP9vR4mT8sW1zL6nB3cJ5hF0gD2a"
```

```text
4c0877d Add payment client
```

The repository now has one commit, `4c0877d`, and the key is in it.

**Step 2: a teammate clones.** Before anyone notices, a teammate clones the repository:

```sh
./run.sh 02
```

The step prints the teammate's log, which shows the same commit, `4c0877d`. The teammate now has
the key on their laptop. Keep this clone in mind; step 7 comes back to it.

**Step 3: the "fix".** The developer replaces the key with an environment variable, commits, and
pushes. A search of the latest files finds nothing:

```sh
./run.sh 03
```

```text
14b2af2 Read payment key from the environment
4c0877d Add payment client
$ git grep dvnlab        # search every file in the latest commit
(no match)
```

There are now two commits. `git grep` searches only the files in the latest snapshot, so it finds
nothing. That is why the "fixed" comment in the review feels right.

**Step 4: anyone can still find it.** Two commands look past the latest snapshot.
`git log -S <text>` lists every commit that added or removed that text, across the whole
history. `git show <commit>:<file>` prints a file as it was in that commit:

```sh
./run.sh 04
```

```text
$ git log -S dvnlab --oneline
14b2af2 Read payment key from the environment
4c0877d Add payment client

$ git show 4c0877d:config.py
PAYMENT_API_KEY = "dvnlabK7Qk2xP9vR4mT8sW1zL6nB3cJ5hF0gD2a"
```

`git log -S` finds both commits: `4c0877d` added the key and `14b2af2` removed it. `git show`
then prints the old `config.py`, key included. Anyone who can clone the repository can run these
two commands. On a public repository, that means anyone at all.

## Why Your Scanner Said "No Leaks"

A *secret scanner* reads code and flags strings that look like passwords, tokens, or keys.
[gitleaks](https://github.com/gitleaks/gitleaks) is a widely used open-source scanner. It can scan
two different things, and the difference matters here. Step 5 runs both:

```sh
./run.sh 05
```

```text
$ gitleaks dir .
INF no leaks found

$ gitleaks git .
Finding:     PAYMENT_API_KEY = "REDACTED"
Secret:      REDACTED
RuleID:      generic-api-key
File:        config.py
Line:        1
Commit:      4c0877dee46258a0a419d77eeb8ef1dde78bc886
WRN leaks found: 1
```

`gitleaks dir` scans the files on disk, which match the latest snapshot, so it finds nothing.
`gitleaks git` scans every commit in the history and finds the key in `4c0877d`. (The lab runs
gitleaks with `--redact`, which hides the secret's value in the report. That's why the output
shows `REDACTED`.)

If your CI pipeline only scans the current files, a deleted secret passes every check. When you
investigate a leak, point the scanner at the history.

## The First Fix Is the Key, Not Git

*Rotating* a secret means creating a new one, switching your application to it, and *revoking*
the old one so it stops working. GitHub's guide on removing sensitive data puts this first:

> If the sensitive data is a secret, such as a password, token, or credential, first revoke or
> rotate the secret. Once the secret has been revoked or rotated and can no longer be used for
> access, you generally don't need to rewrite repository history.

![Two lanes. Rewrite only: history on the server is clean, but the teammate's clone, a fork, and a CI cache still hold a working key, so the leak stays open and the key still needs rotating. Rotate first: the old key is revoked, so the same three copies hold a key that no longer works, the leak is closed, and rewriting history is an optional last step.](/assets/images/posts/git-leaked-secret-history/rotate-vs-rewrite.svg)

The reason is in step 2 of the lab. A teammate already has a full copy of the old history. So
might a *fork* (a copy of the repository under another account), a CI runner, or someone who
scraped the repository. You can't recall those copies, but you can make the key inside them
useless.

Do it in this order:

1. **Create a new key** in the provider's console or API.
2. **Deploy the new key** to every place that uses it. Load it from an environment variable or a
   *secret manager* (a service that stores and hands out credentials, such as AWS Secrets Manager
   or HashiCorp Vault), not from the repository.
3. **Revoke the old key.** Until this step, the leak is still open.
4. **Check the provider's logs** for use of the old key between the push and the revoke. If you
   find use you can't explain, treat it as an incident, not a cleanup.

The order matters. If you revoke the old key before the new one is deployed, your application
stops working until the deploy finishes.

## Do You Still Need to Rewrite History?

*Rewriting history* means replacing existing commits with edited copies, so the secret is gone
from every commit, not only the latest one. After the key is revoked, the copy in history is a
dead key, so a rewrite is optional. GitHub's guide recommends it only for data that can't be
revoked or rotated, such as personal data or intellectual property. In practice, rewrite when:

- the data isn't a credential you can rotate, such as personal data, a customer file, or an
  internal hostname you don't want public;
- your organisation's policy or an audit requires the history to be clean.

If the only problem left is a secret scanner that keeps flagging the old commit, you don't need a
rewrite. GitHub's guide says to mark the secret as revoked in the scanner and leave it in place.

Rewriting also has real costs, which GitHub's guide lists:

- Every commit from the leak onward gets a new ID, which breaks any tooling that depends on
  commit IDs.
- Everyone with a clone has to re-clone, or carefully clean up their copy, before they push again.
- Branch protection that blocks force pushes has to be turned off, at least for a moment.
- The diff view of closed pull requests built on the old history stops working.
- `git filter-repo` removes commit and tag signatures.
- Anyone with an old clone can compare it with the new history and see exactly what you removed.

## Rewriting History with git filter-repo

If you decide to rewrite, `git filter-repo` is the tool GitHub's guide uses. It is a separate
tool, not part of Git itself, and it rewrites every commit in a repository with the rules you give
it. Here the rule replaces the key's text with `***REMOVED***` everywhere it appears. (The lab
key is fake and has no provider, so step 6 assumes the rotation is already done.)

The rewrite runs on a fresh *mirror clone*, a copy of every branch and tag on the server, so that
no branch keeps the old commits. The result is then sent back with a *force push*, which replaces
the server's history with yours even though the two no longer match:

```sh
./run.sh 06
```

The step runs these commands inside the container (lightly simplified; the exact script is
`steps/06-rewrite.sh`):

```sh
git clone --mirror remote.git cleanup.git
cd cleanup.git
printf 'literal:dvnlabK7Qk2xP9vR4mT8sW1zL6nB3cJ5hF0gD2a==>***REMOVED***\n' > /tmp/replacements.txt
git filter-repo --replace-text /tmp/replacements.txt
git push --force --mirror /lab/remote.git
```

```text
--- remote history now:
d2dff7e Read payment key from the environment
eb11257 Add payment client
```

The replacements file has one rule per line in the form `literal:<old text>==><new text>`.
Note that this file contains the real secret. Keep it outside the repository and delete it when
you're done.

Both commit IDs changed (`4c0877d` became `eb11257`), because a commit's ID is computed from its
content. Changing the first commit changes its ID, and the second commit points to the first, so
its ID changes too. This is the side effect every collaborator will notice.

On a server you control, the old commits don't disappear right away. Git keeps commits that no
branch points to for a while, as a safety net. The lab runs `git reflog expire --expire=now --all`
and `git gc --prune=now` on the bare repository to delete them immediately. On GitHub you can't
run those commands yourself; the next section covers what remains there.

## What Still Has a Copy

Step 7 makes a new clone of the cleaned repository and checks the teammate's clone from step 2.
`HEAD~1` means "one commit before the latest", which is the rewritten first commit. The script
prints `(end)` after `git log` so you can see that the search returned nothing:

```sh
./run.sh 07
```

```text
$ git -C fresh log -S dvnlab --oneline        # a new clone
(end)
$ git -C fresh show HEAD~1:config.py
PAYMENT_API_KEY = "***REMOVED***"

$ git -C teammate log -S dvnlab --oneline     # the teammate's old clone
4c0877d Add payment client
```

A new clone is clean: the search finds nothing, and the old `config.py` holds `***REMOVED***`.
The teammate's clone still has the original key, and so does every other copy made before the
rewrite. GitHub's guide lists the places a force push doesn't reach:

- clones and forks of the repository;
- cached views of the old commits, reachable directly by their commit IDs;
- pull requests that reference the old commits.

Add the places your own setup keeps a checkout: CI runner workspaces and caches, build artifacts,
and backups.

There is one more trap. If the teammate runs `git pull` and then `git push` from the old clone,
the old commits go back to the server and the key returns. GitHub's guide calls this
recontamination. Everyone with a clone has to re-clone, or follow the cleanup steps in the
git-filter-repo manual, before they push again.

GitHub Support can remove cached data on GitHub's side, but the guide says Support helps only when
the risk can't be handled by rotating the affected credentials.

This is why rotation comes first. After a rotation, every one of those copies holds a key that
doesn't work.

## Stop the Next One

- **Keep secrets out of the repository.** Read them from environment variables or a secret
  manager, and add `.env` and similar files to `.gitignore`.
- **Scan before the commit exists.** Run gitleaks as a *pre-commit hook*, a script Git runs
  before it creates a commit. If the script finds a secret, Git refuses the commit, so the key
  never lands in history at all. The command scans only the changes you've staged:

  ```sh
  gitleaks git --pre-commit --staged --redact
  ```

  In the lab, with a staged file that holds a key, it prints `leaks found: 1` and exits with
  code 1. A non-zero exit is what makes Git stop the commit. Save the command as
  `.git/hooks/pre-commit` (and make it executable), or run it through the
  [pre-commit](https://pre-commit.com) framework, which gitleaks supports.
- **Scan history in CI.** Use `gitleaks git` on pull requests, not only `gitleaks dir`, so a key
  committed and then deleted inside the same branch is still caught.
- **Turn on push protection** if you use GitHub and your plan includes it. GitHub's guide
  describes it as detecting and preventing pushes that contain hardcoded secrets, before they
  reach the server.

When you finish with the lab:

```sh
./stop.sh
```

## Summary

- Deleting a secret in a new commit only hides it from the latest files. Every clone still has it,
  and `git log -S` finds it.
- `gitleaks dir` scans the current files; `gitleaks git` scans history. Use the second when you
  investigate a leak.
- Fix a leaked credential by rotating it: new key, deploy, revoke the old one, check its logs.
- Rewrite history with `git filter-repo` only when you need to, and expect new commit IDs and
  re-clones.
- A rewrite can't reach existing clones, forks, cached commits, or pull requests, which is why
  rotation comes first.

As a next step, run `gitleaks git .` on one of your own repositories and look at what its history
holds.

## Resources

- [GitHub Docs: Removing sensitive data from a repository](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository)
- [git-filter-repo](https://github.com/newren/git-filter-repo), including the "Sensitive Data
  Removal" section of its manual
- [gitleaks](https://github.com/gitleaks/gitleaks)
- [GitHub Docs: Push protection](https://docs.github.com/en/code-security/secret-scanning/introduction/about-push-protection)
