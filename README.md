# homebrew-coral

The [Homebrew](https://brew.sh) tap for Coral, a tool that
answers the connection alerts of the LuLu firewall on macOS.

```sh
brew install aureuma/coral/coral
coral install
coral permission
coral listen on
```

Coral stays off until `coral listen on`. Setup and requirements:
[Coral's README](https://github.com/Aureuma/coral#readme).

## How this tap works

- The formula builds Coral from a released source archive on your Mac. There are no bottles.
- [`VERSION`](VERSION) is the version of this tap and rises with every change to it. The version
  of the formula comes only from Coral's releases.

## License

[MIT](LICENSE)
