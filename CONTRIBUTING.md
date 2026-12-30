# Contributing to read_aloud

Thanks for helping. This is a small project run by one developer, so a
focused change with a clear reason is the easiest to take in.

## Before you start

Open an issue in this repository for bugs and ideas. For anything bigger
than a small fix, open one before you start, so we can agree on the
approach before you spend time on it.

## Building

A Flutter package, with a comparison app in `example/`. The README says how
it works and where things are.

## Checks

```sh
dart format lib test example/lib example/integration_test
flutter analyze
flutter test
```

The tests need no models, network or sound card. Please check the licence of
any model, voice or package you add, and say in the pull request what it is.
Nothing under the GPL can be added, espeak-ng included.

## Writing the change

- Match the surrounding code. Comments are plain prose about what happens
  and why, not a restatement of the code.
- A behaviour fix comes with a test that fails without it.
- Keep a pull request to one topic. The commit subject says the visible
  change; the body says the cause.

## License

By contributing you agree that your contribution is licensed under this
repository's license, MIT ([LICENSE](LICENSE)). Please sign off your commits
(`git commit -s`) to certify the
[Developer Certificate of Origin](https://developercertificate.org/).

## Security

Please don't report security problems in public issues; see
[SECURITY.md](SECURITY.md).
