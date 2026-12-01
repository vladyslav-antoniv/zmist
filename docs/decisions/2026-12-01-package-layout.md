# Package layout: one target, folders as modules

**Chosen: `ZmistCore` is one SwiftPM target whose `path` is `Sources/`; each
folder of `CLAUDE.md` «Layout» is a folder inside it.**

| Option | For | Against |
|--------|-----|---------|
| One target, folders (chosen) | Matches the layout exactly; `internal` by default, `public` only for what the app uses; fast to change | Layering is a convention, not enforced by the compiler |
| One target per folder | The compiler enforces who may import whom | Every type and init crossing a folder must be `public`; ~15 targets to keep in step; slower to change while contracts are still moving |

Added folders the layout did not name, because something had to hold them:
`Storage/` (database), `Networking/` (HTTP transport protocol),
`Permissions/`, `Onboarding/`, `Settings/`. `CLAUDE.md` «Layout» lists them.

Revisit when the module boundaries settle (after stage 4): splitting a folder
into its own target is mechanical.
