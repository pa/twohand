# Contributing

For anything bigger than a small fix, open an issue first, so we can agree on the idea before you build it. [ROADMAP.md](ROADMAP.md) says what is planned.

1. Make a branch and open a pull request against `main`. Nobody pushes to `main` directly.
2. The tests have to pass on Apple silicon and Intel. If you change a gesture, add a test for it in `Tests/PadKitTests`.
3. The pull request is squashed into one commit, so its title becomes the commit message.

## Releases

For the maintainer:

1. Change `VERSION` in a pull request and merge it.
2. Tag that commit on `main`, for example `git tag v0.3 && git push origin v0.3`.
3. Approve the run under Actions. It builds, signs, checks and publishes.

Release tags cannot be moved or deleted. If a release is broken, publish a newer one.
