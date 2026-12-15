# Writing to GitHub

On github.com, write only to repositories owned by the user "knaka" (`github.com/knaka/*`). Never write to any other repository, even when the user asks for something, such as a pull request, that would normally go there.

Writing means anything that changes a repository or that its owner or others will see, for example:

- `git push`, including pushes of branches and tags
- creating, editing, closing, reopening, merging or converting pull requests
- issues, comments, reviews, review comments, reactions and labels
- releases, discussions, wiki edits, gists under another account, and forks' sync with their upstream
- the same things done through `gh api` or any other client

Reading is always fine: cloning, fetching, `gh pr view`, `gh api` GET requests and so on.

## Forks

A fork owned by knaka is knaka's: pushing to it and opening pull requests within it (base and head both in `knaka/...`) are allowed. A pull request from such a fork to its upstream is a write to the upstream repository, so it is not allowed. `gh pr create` in a fork may default to the upstream as its base: always pass `--repo knaka/<name>` explicitly, or check the base repository first.

## When a request needs a write elsewhere

Do everything up to the write locally (the branch, the commit, the PR title and body in a file), then stop. Tell the user what is ready and give them the exact command to run themselves, for example `gh pr create --repo OWNER/REPO --head knaka:BRANCH --title ... --body-file ...`.
