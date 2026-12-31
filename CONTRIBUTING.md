# Contributing

Contributions to portability, accessibility, testing, documentation, data integrity and source traceability are welcome, subject to the repository's eventual license.

## Start here

1. Check the existing issues and the [user guide](docs/USER_GUIDE.md).
2. Work on a separate branch or fork after the maintainer confirms the contribution terms.
3. Install Julia 1.10 or later and run `julia scripts/setup.jl` from the root.
4. Run `julia --project=. test/runtests.jl`.
5. Make a focused change. Add or update a test when practical.
6. Re-run the offline tests, review the diff, and describe what changed, why, and what was verified.
7. Open a pull request with a concise title.

## Evidence and verification

- Report the Julia version, package versions, OS, command, expected and observed results.
- Use synthetic fixtures for automated tests. Do not add tests that access a real user's account or continuously query Substack.
- For API schema observations, share only minimal, redacted evidence and identify when the schema was observed.
- Do not claim successful validation unless the test actually ran and passed.
- Document changes to archive fields and compatibility with prior versions.
- Never commit real exported Notes, response captures, personal settings, logs, tokens or credentials.

## Changes affecting archive integrity

Preserve existing data and avoid silent overwrites. Explain implications for hashes, manifests, source records, local edits, and recovery. Prefer an explicit migration plan for breaking changes.

See [architecture](docs/ARCHITECTURE.md), [data schema](docs/DATA_SCHEMA.md) and [security guidance](SECURITY.md).
