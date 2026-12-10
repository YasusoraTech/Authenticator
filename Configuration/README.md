# Build settings

These Xcode build settings files come from [xcconfigs](https://github.com/xcconfigs/xcconfigs)
version 1.1, which is in the public domain (see `LICENSE`). The project uses them as the base
settings for its Debug, Release and Application configurations.

The only change from upstream is in `Base/Configurations/Debug.xcconfig`, which drops
`--digest-algorithm=sha1` from the code-signing flags because current Xcode rejects it.
