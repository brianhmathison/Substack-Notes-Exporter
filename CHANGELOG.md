# Changelog

## Unreleased — repository preparation

### Added

- Repository-local Julia environment and one-command setup.
- Offline self-test entry point and proposed GitHub Actions workflow for Windows, macOS and Linux.
- User guide, architecture and output-schema documentation.
- Synthetic examples, contribution and security reporting instructions, citation metadata and publication checklist.
- Optional MIT license template pending the copyright holder's decision.

### Validation status

- Repository configuration and examples were statically checked.
- Julia dependency resolution, self-tests and CI execution remain to be verified on a Julia installation.
- No live Substack requests were made while preparing this package.

## 2.0.0 — Experimental (prepared December 2026)

### Added

- Decoded API body preservation, retrieval metadata and SHA-256 checksums.
- Note and image provenance manifests, observation history and content-addressed snapshots.
- YAML front matter and conservative rich-text conversion.
- Protection of untracked and locally edited Markdown; conflicts and revision backups.
- Content-addressed image downloads, MIME/signature checks, optional refresh and cache validation.
- CSV and JSON indexes, structured logs, checkpoint recovery and an archive lock.
- Offline self-tests.

### Changed

- Updated HTTP.jl timeout and streaming handling for 2.x while retaining a 1.x branch.
- Bounded API retries and request limits.
- The count limit includes added, updated, unchanged and conflicting Notes.
- Source URLs supplied by or constructed from the API are explicitly labeled unverified.

### Known limitations

- Internal Substack endpoints are not guaranteed stable or complete.
- Rich-text conversion is not lossless.
- Existing Version 1 Markdown is untracked and preserved by default.
- No live validation or Julia execution of Version 2.0 has been recorded in this package.

## 1.x — Original exporter

The original Julia exporter was reported to work by its author. It exported authored Notes to Markdown and JSON with optional image downloads, date filtering, settings persistence, duplicate detection and pagination.
