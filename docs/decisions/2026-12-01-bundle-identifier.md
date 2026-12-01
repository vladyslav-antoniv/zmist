# Bundle identifier

**Chosen: `io.github.vladyslav-antoniv.zmist`.**

| Option | For | Against |
|--------|-----|---------|
| `io.github.vladyslav-antoniv.zmist` (chosen) | Derived from the account that owns the repository; no domain needed | Looks odd if the app later moves to its own domain |
| `ua.zmist.Zmist` or a personal domain | Short, brand-like | Needs a domain the owner controls; none is named in the spec |
| `com.vladyslavantoniv.zmist` | Common style | Implies a `.com` domain that may not be his |

The identifier keys the Keychain service, `UserDefaults` and the TCC
permission records. Changing it after users exist re-asks every permission
and loses saved keys, so veto it before the first public build.

Where it lives: `project.yml` (`PRODUCT_BUNDLE_IDENTIFIER`, `bundleIdPrefix`).
