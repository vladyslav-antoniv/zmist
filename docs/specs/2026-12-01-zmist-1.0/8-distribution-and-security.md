# 8. Distribution and security

## 8.1 Release

- Developer ID signing and notarization; a `.dmg` on GitHub Releases and the
  owner's site.
- Updates through Sparkle 2 (EdDSA). An update never restarts the app during a
  recording.
- GitHub Actions builds, signs and notarizes. Certificates, notarization
  credentials and the Sparkle private key exist only as CI secrets.

## 8.2 What never enters the repository

- API keys, tokens, certificates, the Sparkle private key.
- Databases, recordings, screenshots from real calls.
- Anyone's course, work or client files. Test fixtures are written for the
  purpose and contain nothing personal.

`gitleaks` runs in CI and GitHub push protection is on.

## 8.3 Privacy the user is told about

- Audio is not stored. History, files, screenshots and the index stay on the
  Mac (§5.3).
- Zmist reminds the user that the other side should know the conversation is
  being transcribed.
