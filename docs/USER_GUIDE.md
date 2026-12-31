# Substack Notes Exporter

> **Repository-local installation:** The preferred setup for the bundled repository is documented in the [main README](../README.md). The manual package installation steps below remain an alternative for standalone usage. If using the repository environment, run commands with `--project=.` from the repository root.

**Version 2.0.0 — Experimental | Julia**

A command-line utility for exporting publicly accessible Substack Notes into a local, searchable, provenance-aware archive.

The exporter is designed for authors who want to preserve their own writing independently of the platform on which it was published. It creates human-readable Markdown documents, machine-readable JSON records, optional image attachments, and searchable indexes. It also preserves source responses and revision history so that the original material remains available for future verification or reprocessing.

No prior programming experience is required to perform a basic export.

> [!IMPORTANT]
> The original exporter was tested by its author. Version 2.0 includes substantial new functionality and offline self-tests but should be considered experimental until tested on your system. Substack's internal public API is not a documented, guaranteed export interface. An exhausted feed does not establish that every Note ever published has been retrieved.

## Contents

- [What does this program do?](#what-does-this-program-do)
- [Getting started](#getting-started)
- [Your first export](#your-first-export)
- [Understanding the results](#understanding-the-results)
- [Updating an existing archive](#updating-an-existing-archive)
- [Using the archive with Obsidian](#using-the-archive-with-obsidian)
- [Data provenance and limitations](#data-provenance-and-limitations)
- [Troubleshooting](#troubleshooting)
- [Privacy and responsible use](#privacy-and-responsible-use)

## What does this program do?

- Retrieves available Notes authored by a specified public Substack account.
- Filters Notes by publication date and limits the number processed.
- Converts supported plain text and rich text structures into Markdown.
- Preserves extracted JSON and the complete decoded API response bodies returned to the exporter.
- Optionally downloads images from recognized Substack image hosts.
- Calculates SHA-256 checksums for source records, generated documents and downloaded images.
- Preserves previous versions and protects locally edited Markdown unless replacement is explicitly permitted.
- Creates CSV and JSON indexes for locating previously archived Notes.
- Records retrieval timestamps, source URLs, processing results and errors.
- Saves checkpoints to help resume an interrupted export.
- Adds YAML front matter for integration with tools such as Obsidian.

It does not require a Substack password, API key, Python, Conda, Git, Visual Studio Code or a paid third-party service. An internet connection is needed for live exports.

## Getting started

### Step 1. Download the program

1. Open this repository's main page on GitHub.
2. Select the **Code** menu and choose **Download ZIP**.
3. Extract the ZIP archive to a folder on your computer.
4. Locate this file inside the extracted directory:

   ```text
   export_notes_v2_annotated.jl
   ```

The `.jl` extension identifies a Julia source code file. The script contains extensive comments explaining its functions and design.

You do not need to install Git to use a downloaded copy. See [GitHub's guide to downloading source archives](https://docs.github.com/en/repositories/working-with-files/using-files/downloading-source-code-archives).

### Step 2. Install Julia

Julia is a free, open-source programming language. Julia 1.10 or later is recommended, particularly when using HTTP.jl 2.x.

Visit the [official Julia installation page](https://julialang.org/install/) and follow the instructions for your operating system.

- **Windows:** follow the installer instructions. Open a new PowerShell window after installation.
- **macOS:** follow the macOS installation instructions. Open Terminal.
- **Linux:** follow the Linux installation instructions. Open your preferred terminal.

Check that Julia is available by typing the following command at your normal terminal prompt:

```text
julia --version
```

You should see the installed Julia version. If your computer says Julia is not recognized or cannot be found, reopen the terminal and check the installation instructions before continuing.

### Step 3. Install the required Julia packages

Start Julia from your terminal by running:

```text
julia
```

You will see the Julia interactive prompt, usually shown as `julia>`. This is often called the REPL (Read–Evaluate–Print Loop).

At the Julia prompt, enter these two lines, pressing Enter after each:

```julia
using Pkg
Pkg.add(["HTTP", "JSON3", "TimeZones"])
```

Julia will download and prepare the necessary packages. The first installation may take several minutes.

| Package | What it does |
| --- | --- |
| HTTP | Communicates with Substack and downloads images |
| JSON3 | Reads and writes JSON records |
| TimeZones | Converts UTC publication times into local time |
| Dates, SHA, UUIDs, Test | Standard Julia libraries for dates, checksums, unique identifiers and tests; no separate installation required |

Once the installation finishes, leave Julia by entering:

```julia
exit()
```

You should now be back at your regular operating system terminal.

> You generally only need to install the packages once for the active Julia environment. If you switch Julia installations or project environments, you may need to install them again.

### Step 4. Navigate to the folder containing the script

Use the `cd` command, which stands for **change directory**, to navigate to the folder where you extracted the program.

**Windows (PowerShell):**

```powershell
cd "$HOME\Downloads\substack-notes-exporter"
dir
```

**macOS or Linux:**

```bash
cd "$HOME/Downloads/substack-notes-exporter"
ls
```

These are example paths. Replace them with the actual folder name on your computer. The directory listing should include the Julia script. Keep quotation marks around paths that contain spaces.

### Step 5. Run the offline self-tests

In your regular terminal (not at the `julia>` prompt), enter:

```text
julia export_notes_v2_annotated.jl --self-test
```

The self-tests exercise date parsing, hashing, attachment validation, rich text conversion, local file protection, index generation and capture integrity.

They use temporary test files and do not contact Substack or change your real Notes archive.

If tests fail, stop before attempting a live export. Save the error message for troubleshooting. Passing these tests does not guarantee that the live Substack API will behave as expected.

## Your first export

### Step 6. Launch the interactive exporter

From the same terminal directory, run:

```text
julia export_notes_v2_annotated.jl
```

The script will display questions one at a time. A value shown in square brackets is the default. Pressing Enter without typing anything accepts that value.

For the first live test, export just **two Notes** into a new, empty folder.

### Step 7. Answer the prompts

| Prompt | Recommended first test response |
| --- | --- |
| Personal Substack profile URL | Your own profile, such as `https://substack.com/@yourhandle` |
| Start date (YYYY-MM-DD or all) | `all` |
| End date (YYYY-MM-DD or all) | `all` |
| Maximum Notes (positive integer or all) | `2` |
| Download images | `y` if you want to test images; otherwise `n` |
| Refresh previously downloaded image URLs | `n` (asked only if image downloading is enabled) |
| Replace untracked or locally edited Markdown | `n` |
| Destination folder | A new empty folder for the test |
| Time zone | Your local time zone, such as `America/Los_Angeles` |
| Remember settings | `y` if you want to reuse these answers |
| Proceed | `y` |

**Profile:** Use the personal profile URL containing the `@` handle, not the address of a newsletter or an individual article. The distributed script may display the original author's profile by default; replace it with your own.

**Destination:** Enter a complete local path. For example:

- Windows: `C:\Users\YourName\Documents\Notes-Test`
- macOS: `/Users/YourName/Documents/Notes-Test`
- Linux: `/home/yourname/Documents/Notes-Test`

Replace the account name with your own. Paste the path at the prompt without surrounding quotation marks. The script can create missing directories. The default destination is tailored to the original author's OneDrive archive; other users should enter their own intended destination.

**Time zone:** Publication timestamps are normally provided in UTC. The exporter converts them into the selected time zone for date filtering and presentation.

Examples of accepted time zone identifiers:

| Location | Identifier |
| --- | --- |
| California | America/Los_Angeles |
| New York | America/New_York |
| London | Europe/London |
| Berlin | Europe/Berlin |
| Sydney | Australia/Sydney |
| Coordinated Universal Time | UTC |

### Selecting a date range

The dates are inclusive in your selected local time zone.

| Start date | End date | Result |
| --- | --- | --- |
| all | all | All qualifying Notes available through the feed, subject to the maximum count |
| 2026-12-01 | 2026-12-31 | Notes published during December 2026 |
| 2026-01-01 | all | Notes from January 1, 2026 onward |
| all | 2026-12-31 | Notes through December 31, 2026 |

Use `all` for the maximum Notes prompt only after you have successfully tested a small export.

### Step 8. Inspect the results

When the export finishes, open the destination folder in File Explorer or Finder.

Look for the Markdown documents inside the `Notes` directory and the `notes_index.csv` file in the main archive directory.

Check a few Notes against their original Substack pages. Compare the text, publication date, links and any downloaded attachments. A constructed source URL may need to be corrected manually.

If the test is satisfactory, run the program again with your preferred production destination, date range and limit.

## Understanding the results

### Archive directory structure

The exporter creates directories as needed. Not every directory will appear on every run.

```text
Notes Archive/
├── Notes/
│   └── note_123456.md
├── Raw Data/
│   └── note_123456.json
├── Attachments/
├── API Responses/
│   ├── Bodies/
│   └── Captures/
├── Versions/
├── Conflicts/
├── Logs/
├── Manifests/
│   ├── Notes/
│   ├── Note Observations/
│   ├── Images/
│   ├── Image Observations/
│   └── checkpoint.json
├── notes_index.csv
└── notes_index.json
```

The Note ID above is illustrative. The checkpoint is normally removed after an export finishes successfully.

| Location | Contents |
| --- | --- |
| Notes | Current human-readable Markdown documents |
| Raw Data | Extracted Note objects serialized as JSON |
| Attachments | Downloaded image files named using their content checksums |
| API Responses | Preserved decoded response bodies and capture metadata |
| Versions | Distinct generated documents and earlier copies of replaced files |
| Conflicts | Proposed Markdown versions when local changes prevent replacement |
| Logs | Structured JSON Lines execution and error records |
| Manifests | Per-Note and image integrity, source and retrieval records |
| notes_index.csv | Searchable index for spreadsheets |
| notes_index.json | Machine-readable index for scripts and other tools |

### What do the export statuses mean?

| Status | Meaning |
| --- | --- |
| added | A new Markdown document was created |
| updated | An existing Markdown document was replaced |
| unchanged | The generated Markdown matches the current document |
| conflict | An untracked or locally edited document was preserved; a proposed replacement was written separately |

The maximum Notes setting counts every qualifying Note processed, including unchanged and conflicting documents. It does not count only new downloads.

The downloadable images, JSON source records and manifests may change even when the Markdown is classified as unchanged.

### Saved preferences

When you choose to remember settings, the program creates `export_settings.json` next to the Julia script.

The settings file remembers the profile URL, date range, maximum count, image download preference, destination and time zone. Image refresh and local replacement are intentionally requested separately on each run.

You can change a remembered preference at the next prompt. To reset all preferences, close the exporter and rename or remove the settings file.

## Updating an existing archive

The script can be run repeatedly against the same archive directory.

1. Keep your original archive backed up, particularly before upgrading from Version 1.
2. Select the same destination on a subsequent run.
3. Keep the **Replace untracked or locally edited Markdown** answer set to `n` unless you deliberately want replacement.
4. Examine any files written to `Conflicts`.

This is particularly important when migrating Notes exported by Version 1. Those Markdown files have no Version 2 provenance manifest and are therefore considered untracked. If their contents differ from the new generated Markdown, they are preserved by default.

If you explicitly enable replacement, the previous Markdown is backed up first in `Versions`. Backups preserve the original Markdown bytes; relative image references may not render from the backup location. Restore a version to the appropriate Notes directory if you need its original relative links to resolve.

The current index is built from Version 2 manifests, so old files appear in the index after the exporter processes them. Stale or deleted remote Notes are not automatically deleted from your archive.

### Resuming an interrupted export

If a network error or other interruption occurs during export:

1. Keep the destination folder and its contents intact.
2. Rerun the script with the same account, destination and export options.
3. If a compatible checkpoint is available, answer `y` to **Resume interrupted export**.

The saved checkpoint identifies the captured API page, the item position and processing state. If the settings differ, the program preserves the old checkpoint separately rather than applying it to the changed request.

An interruption just before a checkpoint write may cause the last item to be processed again. This is expected; generated content is checked against existing files.

A completed limited export is not an interrupted job. Re-running with the same limit starts a fresh traversal and may process the same Notes again. Increase the limit or use an appropriate date range when retrieving more content.

## Using the archive with Obsidian

[Obsidian](https://obsidian.md/) is optional. The Markdown documents can also be opened with any text editor.

To use Obsidian:

1. Install and open Obsidian.
2. Open the entire archive directory as a vault (or copy the archive into a vault).
3. Open the documents in the `Notes` directory.
4. Keep the relative relationship between `Notes` and `Attachments` intact so image links resolve.
5. If desired, configure Obsidian to exclude archival duplicates in `Versions` and `Conflicts` from searches.

Generated Markdown includes YAML front matter, which exposes document properties. A simplified example:

```yaml
---
title: "Substack Note 123456"
author_handle: "yourhandle"
platform: "Substack"
note_id: "123456"
published: "2026-12-23"
published_utc: "2026-12-23T18:30:00Z"
first_archived_utc: "2026-12-24T15:00:00Z"
source: "https://substack.com/@yourhandle/note/c-123456"
source_status: "constructed_unverified"
body_format: "plain_text"
tags:
  - Substack
  - Notes
  - AllThingsToxic
---
```

The example URL and metadata are illustrative. The current script uses the original project's default tags, including `AllThingsToxic`. They can be changed in the annotated Markdown generation section of the Julia script if desired.

The indexes can also be used with Excel, LibreOffice, Julia, Python, and local document processing or search workflows.

## Data provenance and limitations

This project separates source material from derived content:

```text
Substack API response
        |
        v
Preserved response body + capture metadata + SHA-256
        |
        v
Extracted Note JSON + SHA-256
        |
        v
Markdown document + attachments + version history
        |
        v
Provenance manifest + searchable index
```

SHA-256 checksums help identify changes and detect corruption when compared with a trusted recorded checksum. They do not independently establish the accuracy, authorship or authenticity of a source.

Important limitations:

- The preserved response body is the decoded body received by HTTP.jl, not a recording of the original encrypted or compressed network traffic. Intermediate retry attempts are not all captured.
- Extracted Note JSON is a reserialized subset of the full API response, not a byte-for-byte copy of that response.
- Supported rich text elements are converted conservatively. Some formatting, embeds, videos, polls, replies or other content may not be represented in Markdown. Original fields remain available in the source data when the API supplies them.
- The script selects items attributed to the requested author's account ID. The API determines which items appear in the feed, and this may include some kinds of authored replies.
- API-provided and constructed source URLs are not independently verified. Inspect the original source when accuracy matters.
- Local image cache validation checks saved bytes, not whether a remote image has changed. Refresh is optional.
- Image downloads are limited to recognized hosts, with a 30 MiB maximum, supported MIME types and basic signature checks. This is not a complete image validation or malware detection system.
- API requests use bounded retries; failures of individual image downloads are logged and can be retried on later runs.
- Temporary-file writes and revision backups reduce the risk of incomplete or destructive changes but are not a substitute for regular backups.
- A complete export of the available feed is not proof of a complete historical archive.

The original version was tested by its author. Version 2.0's source was statically reviewed, but its self-tests and live API retrieval require verification on a Julia installation. Check output before treating it as an authoritative archive.

## Troubleshooting

| Problem | Suggested action |
| --- | --- |
| Julia is not recognized / command not found | Reopen the terminal after installation and check `julia --version`. Consult the official Julia installation guide. |
| Package HTTP, JSON3 or TimeZones not found | Start Julia and repeat the package installation from Step 3 in the same active Julia environment. |
| Could not open file | Navigate to the actual extracted directory or use the full path to the script in quotation marks. |
| Invalid profile URL | Enter the personal profile address in the format `https://substack.com/@yourhandle`, without query parameters. |
| HTTP 429 or 503 | Allow time for server rate limits or temporary outages to resolve. Avoid repeatedly restarting or sending requests in rapid succession. |
| HTTP 401, 403 or 404 | Verify that the profile is public and the URL is correct. Substack may restrict the endpoint or change its API. Do not attempt to bypass restrictions. |
| Unexpected feed schema or missing body | Inspect the saved API response and extracted JSON. Substack may have changed its data structure. |
| Image download failed | Inspect the run log. The URL may be unavailable, unsupported, oversized or on an unrecognized host. The Note export may still succeed. |
| Note recorded as conflict | Your existing Markdown has been preserved. Review the proposed file under `Conflicts`. |
| Export interrupted | Rerun with matching settings and use the compatible checkpoint if offered. |
| A lock directory already exists | Confirm that no exporter is currently running. Only if the lock is stale, remove the empty `.export_lock` directory from the destination and retry. |
| No Notes exported | Check the profile, date range, limit and time zone. Check the logs and available feed; not every Note may be accessible through this API. |
| Index incomplete | The index covers Notes with Version 2 manifests. Legacy or partially processed files may not appear. |

For a reproducible problem report, include the Julia version, exporter version, operating system, exact error text and relevant redacted log excerpts. Never publish the entire archive as a debugging attachment.

Official Julia package management guide: [Pkg.jl documentation](https://pkgdocs.julialang.org/).

## Privacy and responsible use

- Use this tool for your own content or material you have authorization to archive.
- Respect Substack's applicable terms, access controls and rate limits.
- Review the contents of full response captures before sharing them; they may contain metadata beyond the visible text of a Note.
- Store the archive separately from the public GitHub repository.
- Do not commit personal settings, logs, raw responses, downloaded media or exported Notes to a public repository unintentionally.

A suggested `.gitignore` for a repository containing this script is:

```gitignore
export_settings.json
.export_lock/
Notes Archive/
Notes-Test/
Notes/
Raw Data/
Attachments/
API Responses/
Versions/
Conflicts/
Logs/
Manifests/
notes_index.csv
notes_index.json
```

If you use a different destination folder within the repository, add that folder to the ignore rules too. Keeping archives outside the repository is recommended. Ignore rules do not remove files that have already been committed.

## License and project status

This is an independent experimental project and is not affiliated with Substack or Obsidian.

Check the repository's license before copying, modifying or redistributing the code. Access to public data does not necessarily grant permission to redistribute the associated content or images.

Contributions, bug reports and improvements to the archive's portability, reliability and provenance are welcome, subject to the repository's license and maintainer's guidance.
