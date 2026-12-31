# Data schema (exporter 2.0.0)

The manifest schema version is **1**. The source API schema is external, undocumented and subject to change. This document describes the exporter-generated records rather than imposing a fixed schema on Substack payloads.

## Latest Note manifest

Path: `Manifests/Notes/note_<id>.json`. Earlier observations are stored under `Manifests/Note Observations/note_<id>/`.

| Field | Type | Meaning |
| --- | --- | --- |
| schema_version | integer | Manifest schema version |
| exporter_version | string | Exporter version |
| note_id, author_id | string | Source identifiers represented as strings |
| author_handle | string | Requested account handle |
| published_utc | string | Original UTC timestamp from API |
| published_local | string | Local date used for filtering |
| first_archived_utc | string | Retrieval timestamp associated with first archived observation |
| last_observed_utc | string | Retrieval time of current captured source |
| processed_utc | string | Time the manifest was generated |
| run_id | string | Identifier of exporter invocation |
| source_url | string | API-supplied or constructed URL |
| source_url_status | string | api_supplied_unverified or constructed_unverified |
| api_capture | string | Relative path to capture metadata |
| api_body_sha256 | string | SHA-256 of decoded response body |
| extracted_json_path | string | Relative path to current extracted JSON |
| extracted_json_sha256 | string | SHA-256 of extracted JSON serialization |
| source_version | string | Relative immutable source snapshot path |
| markdown_path | string | Relative current Markdown path |
| generated_markdown_sha256 | string | SHA-256 of generated candidate |
| generated_version | string | Relative generated snapshot path |
| current_markdown_sha256 | string or null | Digest of actual current Markdown |
| managed_markdown_sha256 | string or null | Last known exporter-managed digest |
| markdown_status | string | added, updated, unchanged, or conflict |
| conflict_path | string or null | Proposed Markdown file on conflict |
| body_format | string | plain_text, editor_json, or unavailable |
| format_warnings | array of strings | Unsupported rich-text nodes or marks |
| attachments | array | Image URLs and optional download/verification metadata |

## API capture record

Path: `API Responses/Captures/<run>_<id>.json`.

Fields: retrieved_utc, run_id, exporter_version, kind, endpoint, query, status, body_sha256, body_bytes, body_path, content_type, http_date, etag, representation.

The referenced body file in `API Responses/Bodies/` contains decoded response bytes. A capture is the final returned response of the HTTP call, not every possible retry response or original wire bytes.

## Image records

Paths: `Manifests/Images/<url_sha256>.json` and `Manifests/Image Observations/`.

A successful observation includes url, url_sha256, content_sha256, filename, path, mime, bytes and retrieved_utc. The attachment entry in a Note manifest may additionally record cache_reused, last_checked_utc, status, error, retained_from_previous and current_download_status as applicable. Status may be available, not_requested or failed. URL hashes identify addresses; content hashes identify the downloaded bytes.

## YAML front matter

Fields: title, author_handle, platform, note_id, published, published_utc, first_archived_utc, source, source_status, body_format and tags.

The published field is a local date. The UTC timestamp retains the original source time. Generated documents expose source URL verification status and supported body format.

## Indexes and settings

The CSV and JSON indexes select fields from the latest Note manifests and add attachment_count. The CSV quotes fields and prefixes formula-like text with an apostrophe; the JSON preserves ordinary values. They may lag an interrupted write or a manual edit until rebuilt.

Saved preferences: profile, start, end, limit, photos, output, zone. Dates and limits accept the string "all"; photos is "y" or "n". Refresh and overwrite choices are requested at runtime, not saved.

See [synthetic examples](../examples/README.md) for illustration. Never treat a sample as real Substack evidence.
