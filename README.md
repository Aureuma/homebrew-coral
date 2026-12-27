# homebrew-coral

The [Homebrew](https://brew.sh) tap for Coral, a tool that
answers the connection alerts of the LuLu firewall on macOS.

```sh
brew install aureuma/coral/coral
coral install
coral permission
coral listen on
```

The Homebrew command works from the first release on; until then, [build from source](https://github.com/Aureuma/coral/blob/main/docs/setup.md#build-from-source). <!-- remove-at-first-release -->

Coral stays off until `coral listen on`. Setup and requirements:
[Coral's README](https://github.com/Aureuma/coral#readme).

## Publishing a fix

1. Publish the release in [Coral](https://github.com/Aureuma/coral).
2. Start the sync: `gh workflow run sync.yml -R Aureuma/homebrew-coral`. It can be started as
   soon as the release is out. Waiting for the schedule is the longest wait by far. It is set to
   run hourly, but GitHub delays scheduled runs, sometimes by hours.
3. When the run has committed the formula: `brew update && brew upgrade coral && coral install`.

## Testing before publishing

```sh
brew ruby -- scripts/smoke.rb --local ~/path/to/coral [COMMIT]
```

This builds a committed state of a clean Coral checkout with this tap's formula template and
leaves it installed as `aureuma/coral/coral`. It never runs `coral install`. To return to the
published build, run `brew update && brew reinstall aureuma/coral/coral`; `brew upgrade coral`
also replaces it once a newer version is released. A failed build leaves no `coral` formula
installed; `brew install aureuma/coral/coral` puts the published one back.

## How this tap works

- The formula builds Coral from a released source archive on your Mac. There are no bottles.
- [`VERSION`](VERSION) is the version of this tap and rises with every change to it. The version
  of the formula comes only from Coral's releases.

## License

[MIT](LICENSE)
