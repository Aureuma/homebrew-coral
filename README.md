# homebrew-coral

The [Homebrew](https://brew.sh) tap for [Coral](https://github.com/Aureuma/coral), a tool that
answers the connection alerts of the LuLu firewall on macOS.

The tap has no formula yet, so there is nothing to install from it. The formula arrives with
the first synchronization after Coral's first release.

- Setup and requirements: [Coral's README](https://github.com/Aureuma/coral#readme)
- Releases: [Coral releases](https://github.com/Aureuma/coral/releases)

## How this tap works

- The formula builds Coral from a released source archive on your Mac. There are no bottles.
- Homebrew runs no background job for Coral. Registering the app is a separate step that you
  run yourself.
- Two version lines exist. [`VERSION`](VERSION) is the version of this tap and rises with every
  change to it. The version of the formula comes only from Coral's releases.

## License

[MIT](LICENSE)
