# Remote setup

- `origin` points to this fork: `github.com/gianlucarenzi/cc65` (was `myfork`)
- `upstream` points to the official repo: `github.com/cc65/cc65` (was `origin`)
- The local `master` branch tracks `origin/master` (this fork)

So `git push` / `git pull` with no arguments operate on this fork by default.
To fetch updates from the official upstream, use `git fetch upstream`.
