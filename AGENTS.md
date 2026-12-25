# Working on this tap

This repository is public. Keep real names, hosts, home paths and private details out of it.

- `VERSION` is the version of the tap, a bare `MAJOR.MINOR.PATCH`. Every change raises PATCH
  in the same commit.
- The formula version comes only from a Coral release. Never edit it by hand.
- No bottles, no `service` block, no `postinstall`, no signing.
- Workflows use only GitHub-owned actions pinned to a full commit SHA, with a read-only token
  unless a job has to write.
- `main` refuses deletion and force pushes.
