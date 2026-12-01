# sqlite-vec: vendored amalgamation

**Chosen: the released amalgamation `sqlite-vec-0.1.9` (`sqlite-vec.c`,
`sqlite-vec.h`, MIT license) is copied into
`Packages/ZmistCore/Vendor/CSQLiteVec/` and compiled as a C target with
`SQLITE_CORE`. It is registered on every connection in GRDB's
`prepareDatabase` with `sqlite3_vec_init`.**

Download: `https://github.com/asg017/sqlite-vec/releases/download/v0.1.9/sqlite-vec-0.1.9-amalgamation.tar.gz`,
SHA-256 `3acd67cb4aff080c7050926fd3cf8227905fe5b7ee3829d8ee5024ab1283cf61`.

| Option | For | Against |
|--------|-----|---------|
| Vendor the amalgamation (chosen) | Pinned by file content; links against the same system SQLite as GRDB; no new package | Updating is a manual copy |
| A third-party Swift wrapper package | One line in `Package.swift` | Not the dependency `CLAUDE.md` pins; the ones that exist bundle their own SQLite, which conflicts with GRDB's |
| Load the extension at runtime (`load_extension`) | No compile step | Apple's system SQLite disables extension loading |

The C target is compiled with `-w`: the upstream file has many 64→32-bit
conversion warnings that are not ours to fix. This is an `unsafeFlags` entry,
allowed because the package is local.

The vectors table is `chunk_vectors` (`vec0`, 768 floats, cosine distance).
768 is `Budgets.embeddingDimensions`, the EmbeddingGemma output size — an
assumption to verify when the Core ML model is chosen.
