//! App-only RPCs, dispatched at service 200.
//!
//! Everything below service 46 belongs to upstream and is routed straight to
//! `Backend::run_service_method`. Service 200 is ours: methods that Amgi needs
//! and upstream has no rpc for, implemented here so the work happens next to
//! the collection instead of as N round trips from Swift.
//!
//! The wire format is JSON, not protobuf — an app-only method has no .proto to
//! regenerate, so a field can be added without touching `scripts/generate-protos.sh`.
//! The price is that none of protobuf's compatibility rules apply, which is why
//! every method here must carry a probe in `RequestProbeCoverageTests`.
//!
//! This builds entirely on rslib's **public** surface —
//! `Backend::run_db_command_bytes` and `text::strip_html_preserving_media_filenames`.
//! No fork, and nothing reaches through a `pub(crate)`.

use anki::backend::Backend;
use anki::text::strip_html_preserving_media_filenames;
use anki_proto::scheduler::SchedTimingTodayResponse;
use anki_proto::scheduler::UpdateStatsRequest;
use prost::Message;
use serde::Deserialize;
use serde::Serialize;
use std::collections::HashMap;
use std::fs::File;

pub const SERVICE: u32 = 200;

const FIND_DUPLICATES: u32 = 0;
const MERGE_REVIEWS: u32 = 1;
const DECK_FILE_PROGRESS: u32 = 2;

/// Upstream's scheduler service, by number because its methods are private.
const SCHEDULER: u32 = 13;
const SCHED_TIMING_TODAY: u32 = 5;
const UPDATE_STATS: u32 = 8;

/// Routes one aux call. `Ok` is the response body, `Err` a serialized
/// `BackendError` — the same convention `run_service_method` uses, so the
/// Swift side's `0 = ok / 1 = error-protobuf` handling is unchanged.
pub fn dispatch(backend: &Backend, method: u32, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    match method {
        FIND_DUPLICATES => find_duplicates(backend),
        MERGE_REVIEWS => merge_reviews(backend, input),
        DECK_FILE_PROGRESS => deck_file_progress(backend, input),
        other => Err(error(
            ErrorKind::InvalidInput,
            format!("unknown aux method {other}"),
        )),
    }
}

// MARK: - findDuplicates

#[derive(Serialize)]
struct DuplicateGroup {
    notetype_id: i64,
    value: String,
    note_ids: Vec<i64>,
}

#[derive(Serialize)]
struct FindDuplicatesResponse {
    groups: Vec<DuplicateGroup>,
}

/// Every group of notes that share a first field, across the whole collection.
///
/// Upstream has exact duplicate matching already (`SearchNode::Duplicates`, the
/// `dupe:` operator) but it answers "who else has *this* value", which serves
/// the add-note warning and not the browser's "show me every duplicate group".
/// Finding all groups needs every note's first field, and there is no bulk note
/// fetch — `GetNote` and `BrowserRowForId` are both one-at-a-time. Hence this:
/// one query, grouped in SQLite, instead of N FFI round trips.
///
/// Matches upstream's definition of a duplicate exactly (see
/// `rslib/src/search/sqlwriter.rs`, `write_dupe`): `csum` is a 32-bit prefilter
/// over the HTML-stripped first field, so the SQL narrows to candidates and the
/// comparison below confirms them on the stripped text. Notes whose first field
/// is empty are not duplicates of each other, the same as upstream.
fn find_duplicates(backend: &Backend) -> Result<Vec<u8>, Vec<u8>> {
    // (mid, csum) is what upstream keys duplicate detection on, and `notes` has
    // an index on csum, so the inner grouping does not table-scan the strings.
    let query = serde_json::json!({
        "kind": "query",
        "sql": "select n.id, n.mid, n.flds from notes n \
                join (select mid, csum from notes group by mid, csum having count(*) > 1) d \
                  on n.mid = d.mid and n.csum = d.csum \
                order by n.mid, n.id",
        "args": [],
        "first_row_only": false,
    });
    let request = serde_json::to_vec(&query)
        .map_err(|e| error(ErrorKind::JsonError, format!("aux: encoding query: {e}")))?;

    let rows: Vec<Row> = serde_json::from_slice(&backend.run_db_command_bytes(&request)?)
        .map_err(|e| error(ErrorKind::JsonError, format!("aux: decoding rows: {e}")))?;

    let groups = group_rows(rows);

    serde_json::to_vec(&FindDuplicatesResponse { groups })
        .map_err(|e| error(ErrorKind::JsonError, format!("aux: encoding response: {e}")))
}

/// Checks `buckets` with `get_mut` before inserting, so the key clones only
/// when a row starts a brand-new group, not once per row.
fn group_rows(rows: Vec<Row>) -> Vec<DuplicateGroup> {
    // Insertion-ordered so the SQL's `order by` survives into the response;
    // HashMap only decides which bucket a row lands in.
    let mut order: Vec<(i64, String)> = Vec::new();
    let mut buckets: HashMap<(i64, String), Vec<i64>> = HashMap::new();

    for Row(id, notetype_id, fields) in rows {
        let first = fields.split('\u{1f}').next().unwrap_or_default();
        let stripped = strip_html_preserving_media_filenames(first);
        if stripped.trim().is_empty() {
            continue;
        }
        let key = (notetype_id, stripped.into_owned());
        match buckets.get_mut(&key) {
            Some(ids) => ids.push(id),
            None => {
                order.push(key.clone());
                buckets.insert(key, vec![id]);
            }
        }
    }

    order
        .into_iter()
        .filter_map(|key| {
            let note_ids = buckets.remove(&key)?;
            // A csum collision, or two notes that differed only in markup that
            // stripping removed, can leave a candidate group of one.
            (note_ids.len() > 1).then(|| DuplicateGroup {
                notetype_id: key.0,
                value: key.1,
                note_ids,
            })
        })
        .collect()
}

/// One row of `select n.id, n.mid, n.flds`. The DB proxy serializes rows as
/// untagged JSON arrays, so this is a tuple struct rather than a named one.
#[derive(Deserialize)]
struct Row(i64, i64, String);

// MARK: - mergeReviews

#[derive(Deserialize)]
struct MergeReviewsRequest {
    /// A closed copy of the other collection.
    path: String,
}

/// Brings the study progress of another copy of the collection into the open
/// one. A package import leaves cards that already exist alone, so on its own
/// it drops the reviews made on one side. `progress.sql` has the rules.
fn merge_reviews(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let request: MergeReviewsRequest = serde_json::from_slice(input)
        .map_err(|e| error(ErrorKind::JsonError, format!("aux: decoding request: {e}")))?;
    progress_of(backend, &request.path, true).map(|_| Vec::new())
}

/// Returns how many cards the closed collection at `path` has progress for that
/// the open one lacks, and with `take` brings it over.
fn progress_of(backend: &Backend, path: &str, take: bool) -> Result<i64, Vec<u8>> {
    let rules = include_str!("../../mac-addon/amgi_sync/progress.sql");
    let (find, rest) = rules.split_once("-- @today").unwrap_or_default();
    let (today, bring_over) = rest.split_once("-- @take").unwrap_or_default();
    query(backend, "attach database ? as other", serde_json::json!([path]))?;
    let counted = in_transaction(backend, || {
        run_script(backend, find)?;
        let count = query(backend, "select count(*) from progress", serde_json::json!([]))?;
        if take {
            let timing = backend.run_service_method(SCHEDULER, SCHED_TIMING_TODAY, &[])?;
            let timing = SchedTimingTodayResponse::decode(timing.as_slice())
                .map_err(|e| error(ErrorKind::ProtoError, format!("aux: decoding the day: {e}")))?;
            let day_start = (timing.next_day_at - 86400) * 1000;
            let studied = query(backend, today, serde_json::json!([day_start]))?;
            run_script(backend, bring_over)?;
            for (deck_id, new_delta, review_delta, millisecond_delta) in rows(&studied)? {
                let counts = UpdateStatsRequest { deck_id, new_delta, review_delta, millisecond_delta };
                backend.run_service_method(SCHEDULER, UPDATE_STATS, &counts.encode_to_vec())?;
            }
        }
        query(backend, "drop table progress", serde_json::json!([]))?;
        Ok(count)
    });
    let detached = query(backend, "detach database other", serde_json::json!([]));
    let counted = rows::<(i64,)>(&counted?)?;
    detached?;
    Ok(counted.first().map_or(0, |row| row.0))
}

fn rows<T: serde::de::DeserializeOwned>(json: &[u8]) -> Result<Vec<T>, Vec<u8>> {
    serde_json::from_slice(json).map_err(|e| error(ErrorKind::JsonError, format!("aux: decoding rows: {e}")))
}

fn run_script(backend: &Backend, sql: &str) -> Result<(), Vec<u8>> {
    for statement in sql.split(";\n").filter(|statement| !statement.trim().is_empty()) {
        query(backend, statement, serde_json::json!([]))?;
    }
    Ok(())
}

// MARK: - deckFileProgress

#[derive(Deserialize)]
struct DeckFileProgressRequest {
    /// An .apkg file.
    path: String,
    take: bool,
}

/// The same for a deck package, which holds a collection with only its cards.
/// A package that was exported without progress has no reviews. Its cards look
/// new and must not reset the ones here.
fn deck_file_progress(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let request: DeckFileProgressRequest = serde_json::from_slice(input)
        .map_err(|e| error(ErrorKind::JsonError, format!("aux: decoding request: {e}")))?;
    let mut collection = tempfile::NamedTempFile::new().map_err(import_error)?;
    unpack_collection(&request.path, collection.as_file_mut()).map_err(import_error)?;
    let path = collection.path().to_string_lossy();

    query(backend, "attach database ? as other", serde_json::json!([path]))?;
    let reviews = query(backend, "select 1 from other.revlog limit 1", serde_json::json!([]));
    query(backend, "detach database other", serde_json::json!([]))?;
    let count = if reviews? == b"[]" { 0 } else { progress_of(backend, &path, request.take)? };
    Ok(count.to_string().into_bytes())
}

/// Newer packages also hold a dummy under the older names, so the newest wins.
fn unpack_collection(package: &str, to: &mut File) -> std::io::Result<()> {
    let mut archive = zip::ZipArchive::new(File::open(package)?)?;
    let name = ["collection.anki21b", "collection.anki21", "collection.anki2"]
        .into_iter()
        .find(|name| archive.index_for_name(name).is_some())
        .ok_or(std::io::ErrorKind::InvalidData)?;
    let mut packed = archive.by_name(name)?;
    if name == "collection.anki21b" {
        zstd::stream::copy_decode(packed, to)
    } else {
        std::io::copy(&mut packed, to).map(|_| ())
    }
}

fn import_error(e: std::io::Error) -> Vec<u8> {
    error(ErrorKind::ImportError, format!("Can't read the deck file: {e}"))
}

fn in_transaction(
    backend: &Backend,
    work: impl FnOnce() -> Result<Vec<u8>, Vec<u8>>,
) -> Result<Vec<u8>, Vec<u8>> {
    backend.run_db_command_bytes(br#"{"kind":"begin"}"#)?;
    let result = work();
    let end: &[u8] = if result.is_ok() { br#"{"kind":"commit"}"# } else { br#"{"kind":"rollback"}"# };
    backend.run_db_command_bytes(end)?;
    result
}

fn query(backend: &Backend, sql: &str, args: serde_json::Value) -> Result<Vec<u8>, Vec<u8>> {
    let request = serde_json::json!({
        "kind": "query", "sql": sql, "args": args, "first_row_only": false,
    });
    backend.run_db_command_bytes(request.to_string().as_bytes())
}

// MARK: - Errors

type ErrorKind = anki_proto::backend::backend_error::Kind;

fn error(kind: ErrorKind, message: String) -> Vec<u8> {
    anki_proto::backend::BackendError {
        message,
        kind: kind as i32,
        ..Default::default()
    }
    .encode_to_vec()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn row(id: i64, notetype_id: i64, fields: &str) -> Row {
        Row(id, notetype_id, fields.to_string())
    }

    #[test]
    fn groups_preserve_first_appearance_order() {
        let rows = vec![
            row(1, 10, "banana\u{1f}b1"),
            row(2, 10, "apple\u{1f}a1"),
            row(3, 10, "banana\u{1f}b2"),
            row(4, 10, "apple\u{1f}a2"),
        ];

        let groups = group_rows(rows);

        assert_eq!(groups.len(), 2);
        assert_eq!(groups[0].notetype_id, 10);
        assert_eq!(groups[0].value, "banana");
        assert_eq!(groups[0].note_ids, vec![1, 3]);
        assert_eq!(groups[1].value, "apple");
        assert_eq!(groups[1].note_ids, vec![2, 4]);
    }

    #[test]
    fn skips_rows_with_empty_first_field() {
        let rows = vec![
            row(1, 10, "\u{1f}rest"),
            row(2, 10, "\u{1f}rest"),
            row(3, 10, "shared\u{1f}x"),
            row(4, 10, "shared\u{1f}y"),
        ];

        let groups = group_rows(rows);

        assert_eq!(groups.len(), 1);
        assert_eq!(groups[0].value, "shared");
        assert_eq!(groups[0].note_ids, vec![3, 4]);
    }

    #[test]
    fn drops_singleton_groups() {
        let rows = vec![
            row(1, 10, "unique\u{1f}x"),
            row(2, 10, "shared\u{1f}x"),
            row(3, 10, "shared\u{1f}y"),
        ];

        let groups = group_rows(rows);

        assert_eq!(groups.len(), 1);
        assert_eq!(groups[0].value, "shared");
        assert_eq!(groups[0].note_ids, vec![2, 3]);
    }
}
