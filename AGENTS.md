# Working on this tap

This repository is public. Keep real names, hosts, home paths and private details out of it.

- `VERSION` is the version of the tap, a bare `MAJOR.MINOR.PATCH`. Every change raises PATCH
  in the same commit.
- The formula version comes only from a Coral release. Never edit it by hand.
- No bottles, no `service` block, no `postinstall`, no signing.
- Workflows use only GitHub-owned actions pinned to a full commit SHA, with a read-only token
  unless a job has to write.
- `main` refuses deletion and force pushes.

## Formula

`packaging/coral.rb.in` is the only source of `Formula/coral.rb`; `scripts/formula.rb` renders
it. After changing the template, render the tracked formula again if there is one.

```sh
ruby scripts/formula.rb --self-test
ruby scripts/formula.rb --render X.Y.Z SHA256
ruby scripts/formula.rb --preview X.Y.Z ARCHIVE scratch/coral.rb
```

With `brew ruby`, put `--` before the script: `brew ruby -- scripts/formula.rb --self-test`.

## Install check

`scripts/smoke.rb` installs and removes the formula for real, with its own temporary tap. It
runs on a clean GitHub runner (`.github/workflows/ci.yml`). It never runs `coral install`.

```sh
brew ruby -- scripts/smoke.rb --preview ARCHIVE VERSION
brew ruby -- scripts/smoke.rb --release vX.Y.Z
brew ruby -- scripts/smoke.rb --local CHECKOUT [COMMIT]
```

`--local` is the maintainer's way to try a commit before a release. It is the only mode that
leaves the formula installed.

## Synchronization

`scripts/sync.rb` follows Coral's latest stable release and accepts it only when the archive,
`checksums.txt` and GitHub's digest agree. It refuses older releases and changed bytes under a
tag.

```sh
ruby scripts/sync.rb --self-test
ruby scripts/sync.rb --check
ruby scripts/sync.rb --render vX.Y.Z
```

`.github/workflows/sync.yml` runs it every hour and on demand, installs a new release on a clean
runner, commits `Formula/coral.rb` and `VERSION` only if `main` has not moved, and then installs
from the public tap. A commit made by the workflow starts no `ci` run.
