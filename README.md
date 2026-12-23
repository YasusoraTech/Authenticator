<img src="docs/icon-rounded.svg" width="96" alt="Offline Authenticator icon" />

# Offline Authenticator

[![CI status](https://github.com/YasusoraTech/Authenticator/actions/workflows/test.yml/badge.svg)](https://github.com/YasusoraTech/Authenticator/actions/workflows/test.yml)
[![MIT License](https://img.shields.io/badge/license-mit-blue.svg?style=flat)](LICENSE.txt)

A two-factor authentication app for iPhone and iPad, for iOS 16 or later. It makes the one-time sign-in codes that websites ask for, and keeps your accounts on your device. See the [landing page](docs/index.html) and the [privacy policy](docs/privacy.html).

- Add accounts with a QR code, an `otpauth://` link, or by typing in the details.
- Import accounts from Google Authenticator transfer QR codes, 2FAS, Aegis, Bitwarden, Ente Auth, LastPass Authenticator and Proton Authenticator. Open **Settings → Import from Another App** to choose an unencrypted export, scan or open a QR image, or paste setup links. Review accounts before importing; existing accounts are kept and duplicates are skipped.
- Accounts are stored in the iOS keychain and are not synced through iCloud.
- Time-based ([RFC 6238](https://tools.ietf.org/html/rfc6238)) and counter-based ([RFC 4226](https://tools.ietf.org/html/rfc4226)) codes.
- Tags and saved filters to organize your accounts.
- Encrypted backups, locked with a passphrase you choose.
- An optional lock that asks for Face ID, Touch ID or your device passcode when you open the app.
- Works offline. The app doesn't connect to the internet on its own; links you tap open in a browser view inside the app.

<img src="docs/screenshots/1-accounts-1206.png" width="250" alt="Screenshot of the account list with tags" /> &nbsp;
<img src="docs/screenshots/2-tag-dark-1206.png" width="250" alt="Screenshot of the accounts with the Studio tag, in dark mode" /> &nbsp;
<img src="docs/screenshots/5-settings-1206.png" width="250" alt="Screenshot of Settings with tags, saved filters and backups" />

## Building

Open `Authenticator.xcodeproj` and run the "Authenticator" scheme. The first time, Xcode downloads the Swift packages below, which needs an internet connection.

- [OneTimePassword](https://github.com/mattrubin/OneTimePassword) generates the codes and stores accounts in the keychain.
- [Base32](https://github.com/mattrubin/Base32) decodes secret keys.
- Shared build settings from [xcconfigs](https://github.com/xcconfigs/xcconfigs) are copied into `Configuration`.

## License

[MIT License](LICENSE.txt). Offline Authenticator is based on [Authenticator](https://github.com/mattrubin/Authenticator), which grew out of the abandoned source for [Google Authenticator](https://code.google.com/p/google-authenticator/) for iOS. The original Google code is licensed under the [Apache License, Version 2.0](https://www.apache.org/licenses/LICENSE-2.0).
