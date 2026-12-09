# Notebook storage

`x.text.store` uses the native `x.sqlite` adapter from kova-pl/data and a SQLite
library with FTS5 enabled. Open a local path with `Store.open`, or use
`:memory:` for a transient notebook. Each store owns a connection. Serialize
calls on that connection and close it when finished. Independent connections
coordinate through SQLite. Missing SQLite and FTS5 support return distinct
`StoreErr` variants.

## Saving notes

`create_note` takes an ID, title, opaque UTF-8 metadata, and a `Document`.
Keep the `NoteVersion` returned by writes or by `read_note`. Pass that version
and the corresponding document as the base of `apply_edit`. Stale versions
return `StoreErr.Conflict`. Each successful mutation advances the notebook's
intent sequence. A note's revision starts at one and advances with its edits.

A delta writes only the block records reported by `compute_block_delta`.
Root order is stored separately and rewritten when that order changes.
`WriteResult.block_rows` counts the affected block rows. Use `update_note`
for title and metadata edits and `delete_note` to remove a note and its index
entries. Loaded documents and search results use the caller's active memory
manager, like the document model.

## Searching

`Store.search(QueryFilter { ... })` accepts a literal tokenized
`TextQuery.Phrase` or an FTS5 `TextQuery.Fts` expression. The FTS columns are
`title`, `plain_text`, and `attributes`. Attributes include inline tag names
and link targets. The exact, case-sensitive `tag` filter accepts names with an
optional leading hash and uses the editor's hashtag rules plus explicit tag
marks. A tag or parent scope selects blocks. Set `note_id` to search one note
and use `limit` and `offset` to page through results.

Hits sort by ascending FTS5 rank, then binary note ID, target kind, and
unsigned block ID. Each hit identifies its snippet field and returns match spans
as half-open UTF-8 byte offsets in the snippet.

## Backups and recovery

`Store.backup(directory)` takes an online SQLite snapshot, checks it, and
publishes a single CRC-32 protected `notebook.ktext` file in a fresh generation
directory. `Store.open_with_backups` accepts a `BackupPolicy` with a directory,
positive intent interval, and result callback. The callback runs synchronously
after a committed write at an interval boundary and reports success or failure
separately from the write. Keep the returned backup path to identify a snapshot
for later recovery.

`verify_store(path)` checks an existing notebook using a read-only connection.
It checks SQLite integrity, foreign keys, the intent sequence, and the document
and search projections. `verify_backup(path, scratch_directory)` also checks
the envelope checksum and validates the FTS postings on a private copy.
`restore_backup(path, directory)` publishes a verified SQLite database in a
new generation directory and returns its path for `Store.open`.

## Verification

Run `bash tests/store/verify.sh` with `kova` on `PATH`. For a source build,
the script stages `x.sql`, `x.sqlite`, and `x.columnar` when available from a
sibling kova-pl/data checkout. Set `KOVA_DATA_ROOT` when the checkout is elsewhere.
