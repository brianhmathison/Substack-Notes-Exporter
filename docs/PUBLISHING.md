# Maintainer publication checklist

This package includes the saved Version 2.0 exporter unchanged, a new repository README and supporting files. The original detailed README is retained as the user guide with a note about the repository-local environment.

## Before publication

- [ ] Review the code and personal defaults (author handle, archive directory and AllThingsToxic tag).
- [ ] Decide whether the repository will be private or public.
- [ ] Select a software license. If choosing MIT, open LICENSE-MIT.example, replace [YEAR] and [COPYRIGHT HOLDER] with the intended legal attribution, rename it LICENSE, and update the license paragraph in README.md and user guide. Only do this with the copyright holder's authorization. Add `license: MIT` to CITATION.cff only after adopting that license.
- [ ] Confirm attribution in CITATION.cff; add the actual repository URL once available. Do not invent a DOI or release date.
- [ ] Install Julia 1.10 or later.
- [ ] From the repository root, run `julia scripts/setup.jl` to resolve a real Manifest.toml. Review package versions and test it; do not hand-create an unverified manifest.
- [ ] Run `julia --project=. test/runtests.jl`. If tests pass, commit the generated Manifest.toml. Investigate failures before sharing.
- [ ] Run a small live export into a separate test directory outside the repository. Compare dates, text and attachments with the original Notes.
- [ ] Check `.gitignore` and review every staged file for private data.
- [ ] Upload or commit the repository files, preserving hidden file names and directory structure.
- [ ] Verify GitHub Actions results in the Actions tab. If the lock file is incompatible across Julia versions, resolve and test appropriate version-specific manifests or adjust CI policy explicitly.
- [ ] Create a GitHub release/tag after validation and record the exact commit and release date. Update the changelog. Optional: register a versioned release with Zenodo for a DOI.

## Uploading without Git

Extract the ZIP, then upload the *contents* of Substack-Notes-Exporter rather than the ZIP itself, to the repository root. Make sure the .github directory and .gitignore are included. For existing repositories, review conflicts before overwriting any files. If a license or README already exists, decide which version to retain rather than automatically replacing it. GitHub Desktop may be easier for directory trees including hidden files.

The package is not uploaded to GitHub automatically. The maintainer is responsible for reviewing, testing and publishing it.
