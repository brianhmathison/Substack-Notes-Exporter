# =======================================================================
# ALL THINGS TOXIC — SUBSTACK NOTES EXPORTER, VERSION 2.0
# =======================================================================
# Experimental archive tool. Based on Brian Mathison's working Julia script.
# Install: julia -e 'using Pkg; Pkg.add(["HTTP", "JSON3", "TimeZones"])'
# Run:     julia export_notes_v2_annotated.jl
# Test:    julia export_notes_v2_annotated.jl --self-test
#
# Design: preserve sources separately from derived Markdown, record retrieval
# metadata and checksums, retain prior versions, and resume interrupted jobs.
# The public Substack endpoints are undocumented; schema changes can break
# this exporter. An exhausted feed is NOT proof of a complete author archive.
# Do not run two exporters against one destination simultaneously.
#
# No credentials are requested. The archive can contain personal metadata:
# keep it private unless you have reviewed the source responses.
# =======================================================================

using HTTP, JSON3, Dates, TimeZones, SHA, UUIDs, Test

const VERSION = "2.0.0"
const BASE = "https://substack.com/api/v1"
const SETTINGS = joinpath(@__DIR__, "export_settings.json")
const HTTP_V2 = Base.pkgversion(HTTP).major >= 2
const MAX_IMAGE = 30 * 1024 * 1024
const MAX_API = 32 * 1024 * 1024
const COUNTER_KEYS = ("added", "updated", "unchanged", "conflict")
const MIME_EXT = Dict("image/jpeg"=>"jpg", "image/png"=>"png",
    "image/webp"=>"webp", "image/gif"=>"gif", "image/avif"=>"avif")

# -----------------------------------------------------------------------
# 1. INPUT, DATES AND BASIC UTILITIES
# -----------------------------------------------------------------------
# Helper functions centralize repeated operations, so main() is concerned
# with workflow rather than the details of keyboard input and conversions.

function ask(label, default="")
    print(label, " [", default, "]: "); flush(stdout)
    s = strip(readline())
    return isempty(s) ? string(default) : String(s)
end

function yes(label, default="n")
    # Treat either "y" or "yes" (case insensitive) as affirmative.
    lowercase(ask(label * " (y/n)", default)) in ("y", "yes")
end

dateoption(s) = lowercase(s) == "all" ? nothing : Date(s, dateformat"yyyy-mm-dd")

function localdate(s, zone)
    # Keep the publication timestamp intact in the manifest. This derivative
    # calendar date is used only for filtering and human-readable display.
    m = match(r"^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(?:\.\d+)?Z$", s)
    isnothing(m) && error("Unsupported UTC timestamp: $s")
    Date(DateTime(astimezone(ZonedDateTime(DateTime(m.captures[1]), tz"UTC"), zone)))
end

utcstamp() = Dates.format(Dates.now(Dates.UTC), dateformat"yyyy-mm-ddTHH:MM:SS.sss") * "Z"
digest(data) = bytes2hex(sha256(data))
filehash(path) = open(io -> bytes2hex(sha256(io)), path)
astext(x) = x isa AbstractString ? String(x) : ""
jsondict(path) = JSON3.read(read(path, String), Dict{String,Any})
# Produce portable paths in manifests, even on Windows.
portable(path) = replace(path, '\\' => '/')

function safeid(x)
    id = string(x)
    occursin(r"^\d+$", id) || error("Invalid numeric Note/account ID: $id")
    id
end

# -----------------------------------------------------------------------
# 2. FILE WRITING, IMMUTABLE CONTENT SNAPSHOTS AND RUN LOG
# -----------------------------------------------------------------------
# Write a temporary file in the destination directory, then move it into
# place. This reduces partial writes; it is not a filesystem transaction
# or a guarantee against power loss / concurrent cloud synchronization.
# Versions preserve preceding content before replacement.

function atomicwrite(path, data)
    mkpath(dirname(path))
    tmp, io = mktemp(dirname(path))
    try
        write(io, data)
        close(io)
        mv(tmp, path; force=true)
    finally
        isopen(io) && close(io)
        isfile(tmp) && rm(tmp)
    end
end

writejson(path, obj) = atomicwrite(path, JSON3.write(obj))

function immutablewrite(path, data)
    # Content-addressed files are never silently changed. A hash mismatch
    # indicates corruption or local editing, so stop rather than overwrite.
    expected = digest(data)
    if isfile(path)
        filehash(path) == expected || error("Archive integrity mismatch: $path")
    else
        atomicwrite(path, data)
    end
    return expected
end

function backup_existing(output, id, path, kind, ext)
    isfile(path) || return nothing
    data = read(path)
    hash = digest(data)
    rel = joinpath("Versions", "note_$id", kind * "_" * hash * "." * ext)
    immutablewrite(joinpath(output, rel), data)
    return portable(rel)
end

function logevent(ctx, event; fields...)
    # JSON Lines: one JSON object per event. A line can be parsed separately
    # by Julia, Python, a text editor, or a later provenance auditing tool.
    record = Dict{String,Any}("utc"=>utcstamp(), "run_id"=>ctx.run,
        "event"=>event, "exporter_version"=>VERSION)
    for (k,v) in fields
        record[string(k)] = v
    end
    open(ctx.log, "a") do io
        println(io, JSON3.write(record))
        flush(io)
    end
end

# -----------------------------------------------------------------------
# 3. HTTP REQUESTS, BOUNDED RETRIES AND RAW RESPONSE PRESERVATION
# -----------------------------------------------------------------------
# HTTP.jl 2.x renamed the timeout options. Keep a compatibility branch for
# HTTP 1.x rather than forcing an upgrade of the user's working installation.
# HTTP 2.x docs: https://juliaweb.github.io/HTTP.jl/stable/guides/client/
# Each API GET allows two configured retries after the initial request,
# subject to the library-managed retry policy and transport behavior. Redirects are disabled. No authentication or cookie data is saved.
# Capture the final returned response, not intermediate retry responses.
# The capture is the exact decoded response BODY exposed by HTTP.jl, not
# original compressed network bytes, headers in wire order, or TLS traffic.

function httpoptions()
    HTTP_V2 ?
        (connect_timeout=10, read_idle_timeout=30, request_timeout=90) :
        (readtimeout=30,)
end

function getjson(ctx, url; query=Dict{String,String}(), kind="feed")
    # Preserve response bytes before parsing; String(Vector{UInt8}) may
    # consume the input buffer, so parse a copy rather than the sole copy.
    # max_decompressed_size is the HTTP 2.x API response memory bound.
    extra = HTTP_V2 ? (max_decompressed_size=MAX_API,) : NamedTuple()
    r = HTTP.get(url; query=query, httpoptions()..., extra...,
        redirect=false, retry=true, retries=2, status_exception=false)
    bytes = r.body
    length(bytes) <= MAX_API || error("API response exceeds 32 MiB")
    captured = utcstamp()
    hash = digest(bytes)
    # Deduplicate full response bodies across all runs while keeping one
    # request metadata record per capture, even if the response is identical.
    bodyrel = joinpath("API Responses", "Bodies", hash * ".bin")
    immutablewrite(joinpath(ctx.output, bodyrel), bytes)
    caprel = joinpath("API Responses", "Captures", ctx.run * "_" * string(uuid4()) * ".json")
    meta = Dict("retrieved_utc"=>captured, "run_id"=>ctx.run,
        "exporter_version"=>VERSION, "kind"=>kind, "endpoint"=>url,
        "query"=>query, "status"=>r.status, "body_sha256"=>hash,
        "body_bytes"=>length(bytes), "body_path"=>portable(bodyrel),
        "content_type"=>HTTP.header(r,"Content-Type",""),
        "http_date"=>HTTP.header(r,"Date",""),
        "etag"=>HTTP.header(r,"ETag",""),
        "representation"=>"decoded HTTP response body")
    writejson(joinpath(ctx.output, caprel), meta)
    logevent(ctx, "api_capture"; capture=portable(caprel), status=r.status, sha256=hash)
    r.status == 200 || error("API HTTP status $(r.status); see $caprel")
    data = JSON3.read(String(copy(bytes)), Dict{String,Any})
    return (data=data, capture=portable(caprel), retrieved=captured, hash=hash)
end

function readcapture(output, capture)
    # Resume uses the exact saved page, not a fresh potentially changed feed.
    meta = jsondict(joinpath(output, capture))
    path = joinpath(output, meta["body_path"])
    bytes = read(path)
    digest(bytes) == meta["body_sha256"] || error("Saved API page checksum mismatch")
    meta["status"] == 200 || error("Saved API page was not successful")
    (data=JSON3.read(String(copy(bytes)), Dict{String,Any}), capture=capture,
        retrieved=meta["retrieved_utc"], hash=meta["body_sha256"])
end

# -----------------------------------------------------------------------
# 4. RICH TEXT AND ATTACHMENT DISCOVERY
# -----------------------------------------------------------------------
# The original body field remains the preferred plain-text fallback. Some
# Notes expose editor JSON (e.g. ProseMirror). Render common nodes and marks
# conservatively, without evaluating HTML or code. Unknown nodes are flagged
# and their textual children retained when possible. All original fields
# survive in the extracted JSON and in the full API response regardless.
# This is not a lossless rich-text converter or a recreation of Substack UI.
# Original body strings are retained verbatim; Markdown clients may render
# embedded markup. Review untrusted content before opening it in a viewer.

function httpurl(x)
    x isa AbstractString || return false
    # Reject spaces, control characters, angle brackets and raw parentheses
    # before embedding a URL in Markdown.
    occursin(r"^https?://.+$", x) &&
        all(c -> !isspace(c) && Int(c) > 31 && !(c in ('<','>','(',')')), x)
end

function escape_md(s)
    # Escape punctuation that could accidentally acquire Markdown meaning.
    special = Set(['\\', '`', '*', '_', '[', ']', '<', '>', '~'])
    join((c in special ? "\\" * string(c) : string(c)) for c in s)
end

function rendernode(n, unknown)
    n isa AbstractDict || return ""
    t = get(n,"type","")
    children = get(n,"content",[])
    parts = children isa AbstractVector ? [rendernode(c,unknown) for c in children] : String[]
    inner = join(parts)
    attrs = get(n,"attrs",Dict())
    attrs isa AbstractDict || (attrs = Dict())
    if t == "text"
        out = escape_md(astext(get(n,"text","")))
        marks = get(n,"marks",[])
        if marks isa AbstractVector
            for m in marks
                m isa AbstractDict || continue
                mark = get(m,"type","")
                ma = get(m,"attrs",Dict())
                if mark in ("bold","strong")
                    out = "**" * out * "**"
                elseif mark in ("italic","em")
                    out = "*" * out * "*"
                elseif mark in ("strike","strikethrough")
                    out = "~~" * out * "~~"
                elseif mark == "code"
                    # HTML code tag is avoided; handle embedded backticks.
                    raw = astext(get(n,"text",""))
                    longest = maximum([0; [length(m.match) for m in eachmatch(r"`+",raw)]])
                    fence = repeat("`",longest+1)
                    out = fence * " " * raw * " " * fence
                elseif mark == "link" && ma isa AbstractDict && httpurl(get(ma,"href",nothing))
                    out = "[" * out * "](<" * ma["href"] * ">)"
                else
                    push!(unknown, "mark:" * string(mark))
                end
            end
        end
        return out
    elseif t == "doc"
        return inner
    elseif t in ("paragraph","caption")
        return inner * "\n\n"
    elseif t == "heading"
        level = get(attrs,"level",2)
        level = level isa Integer ? clamp(level,1,6) : 2
        return repeat("#", level) * " " * inner * "\n\n"
    elseif t in ("hardBreak","hard_break")
        return "  \n"
    elseif t in ("horizontalRule","horizontal_rule")
        return "\n---\n\n"
    elseif t in ("blockquote","blockQuote")
        return join(["> " * l for l in split(strip(inner),'\n')],"\n") * "\n\n"
    elseif t in ("bulletList","bullet_list","orderedList","ordered_list")
        ordered = t in ("orderedList","ordered_list")
        firstnum = get(attrs,"start",get(attrs,"order",1))
        firstnum = firstnum isa Integer ? clamp(firstnum,1,10^6) : 1
        lines = String[]
        for (i,p) in enumerate(parts)
            prefix = ordered ? string(firstnum+i-1)*". " : "- "
            push!(lines,prefix * replace(strip(p),"\n"=>"\n" * repeat(" ",length(prefix))))
        end
        return join(lines,"\n") * "\n\n"
    elseif t in ("listItem","list_item")
        return inner
    elseif t in ("codeBlock","code_block")
        # Preserve literal text inside an indented code block.
        raw = join([astext(get(c,"text","")) for c in children if c isa AbstractDict])
        return "\n" * join(["    " * l for l in split(raw,'\n')],"\n") * "\n\n"
    elseif t == "image"
        src = get(attrs,"src",nothing)
        return httpurl(src) ? "\n[Original inline image](<$src>)\n\n" : ""
    else
        push!(unknown,"node:" * string(t))
        return inner * escape_md(astext(get(n,"text","")))
    end
end

function richdocument(note)
    for key in ("body_json","bodyJson","bodyJSON","body","content")
        v = get(note,key,nothing)
        if v isa AbstractString && key != "body"
            v = try JSON3.read(v,Dict{String,Any}) catch; nothing end
        end
        v isa AbstractDict || continue
        get(v,"type","") == "doc" && return v
        # Some APIs wrap a document in another named field.
        for k in ("doc","document")
            d = get(v,k,nothing)
            d isa AbstractDict && get(d,"type","") == "doc" && return d
        end
    end
    nothing
end

function bodytext(note)
    doc = richdocument(note)
    plain = astext(get(note,"body",""))
    unknown = Set{String}()
    if doc !== nothing
        rendered = strip(rendernode(doc,unknown))
        if !isempty(rendered)
            # Prefer known rich text only; if unknown elements occur, use the
            # authoritative plain body when available rather than hide text.
            if isempty(unknown) || isempty(strip(plain))
                return (text=String(rendered), mode="editor_json", warnings=sort!(collect(unknown)))
            end
        end
    end
    if !isempty(strip(plain))
        return (text=plain, mode="plain_text", warnings=sort!(collect(unknown)))
    end
    # HTML is not executed or converted heuristically into misleading text.
    # A copy of HTML fields remains recoverable from the original JSON.
    (text="[No supported text representation; inspect the extracted JSON and API capture.]",
     mode="unavailable", warnings=collect(union(unknown,Set(["missing_supported_body"]))))
end

function images(note)
    urls = String[]
    attachments = get(note,"attachments",[])
    if attachments isa AbstractVector
        for a in attachments
            a isa AbstractDict || continue
            get(a,"type","") in ("image","photo") || continue
            nested = get(a,"image",nothing)
            for u in (get(a,"url",nothing),get(a,"image_url",nothing),
                      nested isa AbstractDict ? get(nested,"url",nothing) : nothing)
                if u isa AbstractString && startswith(u,"https://") && httpurl(u)
                    push!(urls,String(u)); break
                end
            end
        end
    end
    # Include known inline image nodes from supported editor JSON.
    doc = richdocument(note)
    function walk(n)
        n isa AbstractDict || return
        a = get(n,"attrs",nothing)
        if get(n,"type","") == "image" && a isa AbstractDict
            u = get(a,"src",nothing)
            u isa AbstractString && startswith(u,"https://") && httpurl(u) && push!(urls,String(u))
        end
        cs = get(n,"content",[])
        cs isa AbstractVector && foreach(walk,cs)
    end
    doc !== nothing && walk(doc)
    unique(urls)
end

# -----------------------------------------------------------------------
# 5. IMAGE DOWNLOAD AND INTEGRITY CHECKS
# -----------------------------------------------------------------------
# Use the URL hash as an identity for its source address, and a separate
# full SHA-256 digest of image bytes as integrity evidence. Image content
# lives under a content-addressed filename. A URL cache records both hashes.
# Cache reuse checks local bytes against the recorded digest, but it does
# NOT establish that the remote image has not changed; refresh is optional.

function imagehost(url)
    startswith(url,"https://") || error("Image URL must use HTTPS")
    host = lowercase(string(HTTP.URI(url).host))
    (host == "substackcdn.com" || endswith(host,".substackcdn.com") ||
        host == "substack-post-media.s3.amazonaws.com") || error("Unrecognized image host: $host")
    host
end

function image_signature(bytes,mime)
    # Basic signature validation, not a full image decoder or malware scan.
    n = length(bytes)
    if mime == "image/png"
        return n >= 8 && bytes[1:8] == UInt8[0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a]
    elseif mime == "image/jpeg"
        return n >= 3 && bytes[1:3] == UInt8[0xff,0xd8,0xff]
    elseif mime == "image/gif"
        return n >= 6 && bytes[1:6] in (collect(codeunits("GIF87a")),collect(codeunits("GIF89a")))
    elseif mime == "image/webp"
        return n >= 12 && bytes[1:4] == collect(codeunits("RIFF")) &&
            bytes[9:12] == collect(codeunits("WEBP"))
    elseif mime == "image/avif"
        return n >= 16 && bytes[5:8] == collect(codeunits("ftyp")) &&
            any(i -> bytes[i:i+3] in (collect(codeunits("avif")),collect(codeunits("avis"))),
                9:4:min(n-3,64))
    end
    false
end

function photo(ctx,url,refresh)
    imagehost(url)
    urlhash = digest(url)
    cachepath = joinpath(ctx.output,"Manifests","Images",urlhash*".json")
    if !refresh && isfile(cachepath)
        cached = jsondict(cachepath)
        filename = cached["filename"]
        # Do not use a cached name that could escape the Attachments folder.
        occursin(r"^[0-9a-f]{64}\.(jpg|png|webp|gif|avif)$",filename) || error("Invalid image cache filename")
        path = joinpath(ctx.output,"Attachments",filename)
        if isfile(path) && filehash(path) == cached["content_sha256"]
            return merge(cached, Dict("cache_reused"=>true,"last_checked_utc"=>utcstamp()))
        end
        logevent(ctx,"image_cache_mismatch"; url=url)
    end

    # HTTP.open in 2.x returns Response, not the callback's return value.
    # Save the bytes/MIME in an outer Ref so both supported versions work.
    result = Ref{Any}(nothing)
    HTTP.open("GET",url; httpoptions()...,redirect=false,retry=false,status_exception=false) do stream
        response = HTTP.startread(stream)
        response.status == 200 || error("Image HTTP status $(response.status)")
        mime = lowercase(strip(first(split(HTTP.header(response,"Content-Type",""),';'))))
        haskey(MIME_EXT,mime) || error("Unsupported image type: $mime")
        bytes = read(stream,MAX_IMAGE+1)
        length(bytes) <= MAX_IMAGE || error("Image exceeds 30 MiB")
        image_signature(bytes,mime) || error("Image signature does not match $mime")
        result[] = (bytes=bytes,mime=mime)
    end
    result[] === nothing && error("Image stream did not return data")
    data,mime = result[].bytes,result[].mime
    hash = digest(data)
    filename = hash * "." * MIME_EXT[mime]
    rel = joinpath("Attachments",filename)
    immutablewrite(joinpath(ctx.output,rel),data)
    meta = Dict("url"=>url,"url_sha256"=>urlhash,"content_sha256"=>hash,
        "filename"=>filename,"path"=>portable(rel),"mime"=>mime,
        "bytes"=>length(data),"retrieved_utc"=>utcstamp())
    # Preserve older URL observations before changing the current pointer.
    observation = joinpath(ctx.output,"Manifests","Image Observations",
        urlhash * "_" * string(uuid4()) * ".json")
    writejson(observation,meta)
    writejson(cachepath,meta)
    logevent(ctx,"image_download"; url=url,sha256=hash,path=portable(rel))
    merge(meta,Dict("cache_reused"=>false))
end

# -----------------------------------------------------------------------
# 6. MARKDOWN, YAML AND NOTE PROVENANCE
# -----------------------------------------------------------------------
# JSON string literals are valid YAML quoted scalars, so JSON3 can perform
# escaping of quotes and newlines. Retain the first export date in Markdown
# to avoid changing an otherwise identical document on every download.
# Full observation timestamps and original timestamps live in manifests.

yamlstr(x) = JSON3.write(string(x))

function sourceurl(note,handle,id)
    u = get(note,"canonical_url",nothing)
    if httpurl(u) && startswith(u,"https://")
        return (url=String(u), origin="api_supplied_unverified")
    end
    # Maintain the prior script's fallback pattern, but do not claim it
    # is a verified canonical URL; the actual route may be different.
    (url="https://substack.com/@$handle/note/c-$id",origin="constructed_unverified")
end

function markdown(note,handle,id,day,firstseen,src,body,attachments)
    lines = [
        "---",
        "title: " * yamlstr("Substack Note $id"),
        "author_handle: " * yamlstr(handle),
        "platform: " * yamlstr("Substack"),
        "note_id: " * yamlstr(id),
        "published: " * yamlstr(day),
        "published_utc: " * yamlstr(note["date"]),
        "first_archived_utc: " * yamlstr(firstseen),
        "source: " * yamlstr(src.url),
        "source_status: " * yamlstr(src.origin),
        "body_format: " * yamlstr(body.mode),
        "tags:", "  - Substack", "  - Notes", "  - AllThingsToxic",
        "---", "",
        "# Substack Note $id", "",
        "**Author:** @$handle", "",
        "**Published:** $day", "",
        "**Source:** <" * src.url * "> (" * src.origin * ")", "",
        "---", "", body.text, ""
    ]
    !isempty(body.warnings) && push!(lines,"*Formatting limitations: inspect the associated JSON record.*","")
    for a in attachments
        url = a["url"]
        push!(lines,"Original image: <$url>","")
        if haskey(a,"filename")
            push!(lines,"![](../Attachments/" * a["filename"] * ")","")
        elseif get(a,"status","") == "failed"
            push!(lines,"[Local download unavailable.]","")
        end
    end
    join(lines,"\n") * "\n"
end

function save_note(ctx,note,handle,day,download,refresh,overwrite,page)
    id = safeid(note["id"])
    raw = joinpath(ctx.output,"Raw Data","note_$id.json")
    md = joinpath(ctx.output,"Notes","note_$id.md")
    mf = joinpath(ctx.output,"Manifests","Notes","note_$id.json")
    old = isfile(mf) ? jsondict(mf) : Dict{String,Any}()
    firstseen = get(old,"first_archived_utc",page.retrieved)
    src = sourceurl(note,handle,id)
    body = bodytext(note)
    attachments = Dict{String,Any}[]

    # Attachment failures do not discard the source Note. The warning, URL
    # and error are recorded; the next run can retry the missing attachment.
    for url in images(note)
        a = Dict{String,Any}("url"=>url,"status"=>"not_requested")
        if download
            try
                a = merge(photo(ctx,url,refresh),Dict("status"=>"available"))
            catch e
                e isa InterruptException && rethrow()
                a["status"] = "failed"; a["error"] = sprint(showerror,e)
                logevent(ctx,"image_failed"; note_id=id,url=url,error=a["error"])
                @warn "Image download failed" url exception=e
            end
        end
        push!(attachments,a)
    end

    # A previous local image is never deleted. If a later run has downloads
    # disabled (or a refresh fails), retain known verified local references.
    for a in attachments
        get(a,"status","") == "available" && continue
        for previous in get(old,"attachments",[])
            get(previous,"url","") == a["url"] || continue
            filename = get(previous,"filename","")
            occursin(r"^[0-9a-f]{64}\.(jpg|png|webp|gif|avif)$",filename) || continue
            imgpath = joinpath(ctx.output,"Attachments",filename)
            if isfile(imgpath) && filehash(imgpath) == get(previous,"content_sha256","")
                status = a["status"]
                merge!(a,previous)
                a["status"] = "available"
                a["retained_from_previous"] = true
                a["current_download_status"] = status
                break
            end
        end
    end

    # Every distinct source serialization and generated candidate is preserved,
    # independent of the current Markdown file and any user edits. Snapshots
    # preserve exact bytes: relative image links in older version files are
    # relative to Notes, not Versions. Restore to Notes to render them.
    rawtext = JSON3.write(note)
    rawhash = digest(rawtext)
    rawversion = joinpath("Versions","note_$id","source_" * rawhash * ".json")
    immutablewrite(joinpath(ctx.output,rawversion),rawtext)

    text = markdown(note,handle,id,day,firstseen,src,body,attachments)
    mdhash = digest(text)
    generated = joinpath("Versions","note_$id","generated_" * mdhash * ".md")
    immutablewrite(joinpath(ctx.output,generated),text)

    # Preserve any replaced older raw file, including one from v1.
    if !isfile(raw) || filehash(raw) != rawhash
        backup_existing(ctx.output,id,raw,"previous_raw","json")
        atomicwrite(raw,rawtext)
    end

    # Detect local changes using the last known managed Markdown hash.
    # Missing manifest = untracked legacy file; do not overwrite it silently.
    existing = isfile(md) ? filehash(md) : nothing
    managed = get(old,"managed_markdown_sha256",nothing)
    conflictpath = nothing
    if existing == mdhash
        status = "unchanged"; managed = mdhash
    elseif existing !== nothing && existing != managed && !overwrite
        status = "conflict"
        conflictpath = portable(joinpath("Conflicts","note_$(id)_$(mdhash).md"))
        immutablewrite(joinpath(ctx.output,conflictpath),text)
        @warn "Local/untracked Markdown preserved; proposed version saved" id conflictpath
    else
        status = existing === nothing ? "added" : "updated"
        backup_existing(ctx.output,id,md,"previous_markdown","md")
        atomicwrite(md,text)
        managed = mdhash
    end

    # Separate the source checksum, generated Markdown checksum, actual
    # current file checksum and last exporter-managed checksum. They need
    # not be identical, particularly if Markdown has been locally edited.
    manifest = Dict{String,Any}(
        "schema_version"=>1,"exporter_version"=>VERSION,"note_id"=>id,
        "author_handle"=>handle,"author_id"=>string(get(note,"user_id","")),
        "published_utc"=>note["date"],"published_local"=>string(day),
        "first_archived_utc"=>firstseen,"last_observed_utc"=>page.retrieved,
        "processed_utc"=>utcstamp(),"run_id"=>ctx.run,
        "source_url"=>src.url,"source_url_status"=>src.origin,
        "api_capture"=>page.capture,"api_body_sha256"=>page.hash,
        "extracted_json_path"=>portable(relpath(raw,ctx.output)),
        "extracted_json_sha256"=>rawhash,"source_version"=>portable(rawversion),
        "markdown_path"=>portable(relpath(md,ctx.output)),
        "generated_markdown_sha256"=>mdhash,"generated_version"=>portable(generated),
        "current_markdown_sha256"=>(isfile(md) ? filehash(md) : nothing),
        "managed_markdown_sha256"=>managed,"markdown_status"=>status,
        "conflict_path"=>conflictpath,"body_format"=>body.mode,
        "format_warnings"=>body.warnings,"attachments"=>attachments)
    # Per-note observations link each retrieval to its source and hashes.
    # An immutable unique observation precedes replacement of latest manifest.
    obs = joinpath(ctx.output,"Manifests","Note Observations","note_$id",
        ctx.run * "_" * string(uuid4()) * ".json")
    writejson(obs,manifest)
    writejson(mf,manifest)
    logevent(ctx,"note_export"; note_id=id,status=status,raw_sha256=rawhash,
        generated_sha256=mdhash,capture=page.capture)
    return status
end

# -----------------------------------------------------------------------
# 7. SEARCHABLE CSV AND JSON INDEX
# -----------------------------------------------------------------------
# Rebuild from the latest per-Note manifests, not just the current page.
# Legacy v1 Notes become indexed when this exporter observes them.
# CSV escapes embedded quotes; prefix spreadsheet formula-like values
# with an apostrophe to avoid triggering evaluation in spreadsheet apps.

function csvfield(value)
    s = value === nothing ? "" : string(value)
    if occursin(r"^\s*[=+@-]",s)
        s = "'" * s
    end
    "\"" * replace(s,"\""=>"\"\"") * "\""
end

function rebuild_index(output)
    folder = joinpath(output,"Manifests","Notes")
    records = Dict{String,Any}[]
    if isdir(folder)
        for f in sort(readdir(folder))
            occursin(r"^note_\d+\.json$",f) || continue
            push!(records,jsondict(joinpath(folder,f)))
        end
    end
    sort!(records; by=r->(get(r,"published_utc",""),get(r,"note_id","")),rev=true)
    fields = ["note_id","author_handle","published_local","published_utc",
        "source_url","source_url_status","first_archived_utc","last_observed_utc",
        "markdown_status","body_format","markdown_path","extracted_json_path",
        "extracted_json_sha256","generated_markdown_sha256","current_markdown_sha256",
        "api_capture","api_body_sha256","conflict_path","attachment_count"]
    rows = Dict{String,Any}[]
    for m in records
        row = Dict{String,Any}(k=>get(m,k,nothing) for k in fields)
        row["attachment_count"] = length(get(m,"attachments",[]))
        push!(rows,row)
    end
    csv = IOBuffer()
    println(csv,join(csvfield.(fields),","))
    for r in rows
        println(csv,join([csvfield(r[k]) for k in fields],","))
    end
    atomicwrite(joinpath(output,"notes_index.csv"),take!(csv))
    writejson(joinpath(output,"notes_index.json"),rows)
    length(rows)
end

# -----------------------------------------------------------------------
# 8. CHECKPOINTS AND PAGE PROCESSING
# -----------------------------------------------------------------------
# Persist the current captured page, item offset, seen IDs, cursor history
# and counters after every item. The checkpoint is tied to the account and
# the user's settings. A crash immediately before checkpoint write can
# replay the last item; content snapshots and local hashes make this safe,
# though status counts can then differ from those of an uninterrupted run.

function checkpoint!(path,state)
    writejson(path,state)
end

function runfeed(ctx,handle,uid,zone,start,finish,limit,download,refresh,overwrite,config)
    cp = joinpath(ctx.output,"Manifests","checkpoint.json")
    if isfile(cp)
        saved = jsondict(cp)
        if get(saved,"config",nothing) == config && yes("Resume interrupted export","y")
            state = saved
        else
            # Keep the discarded checkpoint for investigation, rather than
            # applying it to a different account/date range or deleting it.
            abandoned = joinpath(ctx.output,"Manifests","Abandoned Checkpoints",string(uuid4())*".json")
            atomicwrite(abandoned,read(cp))
            state = nothing
        end
    else
        state = nothing
    end
    if state === nothing
        state = Dict{String,Any}("config"=>config,"cursor"=>nothing,
            "capture"=>nothing,"next_index"=>1,"seen"=>String[],
            "cursors"=>String[],"counts"=>Dict(k=>0 for k in COUNTER_KEYS))
        checkpoint!(cp,state)
    end
    seen = Set{String}(state["seen"])
    cursors = Set{String}(state["cursors"])
    counts = state["counts"]
    total() = sum(values(counts))

    while true
        # A resumed run may already have reached the requested limit.
        if limit !== nothing && total() >= limit
            break
        end
        if state["capture"] === nothing
            query = Dict("types[]"=>"note")
            state["cursor"] !== nothing && (query["cursor"]=state["cursor"])
            page = getjson(ctx,"$BASE/reader/feed/profile/$uid";query=query,kind="feed")
            state["capture"] = page.capture
            state["next_index"] = 1
            checkpoint!(cp,state)
        else
            page = readcapture(ctx.output,state["capture"])
        end
        items = get(page.data,"items",nothing)
        items isa AbstractVector || error("Unexpected feed schema: missing items vector")
        for i in Int(state["next_index"]):length(items)
            item = items[i]
            note = item isa AbstractDict ? get(item,"comment",nothing) : nothing
            if note isa AbstractDict && string(get(note,"user_id","")) == uid
                id = safeid(note["id"])
                if !(id in seen)
                    day = localdate(note["date"],zone)
                    if (start === nothing || day >= start) &&
                       (finish === nothing || day <= finish)
                        status = save_note(ctx,note,handle,day,download,refresh,overwrite,page)
                        counts[status] += 1
                        println("$status: $id ($day)")
                    end
                    push!(seen,id)
                end
            end
            # Advance only after successful processing; failures leave the
            # previous offset intact so the item can be retried on resume.
            state["next_index"] = i+1
            state["seen"] = sort!(collect(seen))
            checkpoint!(cp,state)
            limit !== nothing && total() >= limit && break
        end
        limit !== nothing && total() >= limit && break
        next = get(page.data,"nextCursor",nothing)
        if next === nothing || next == ""
            println("Available API feed exhausted (not proof of complete archive).")
            # Retain the checkpoint until index rebuild and logging succeed.
            break
        end
        cursor = string(next)
        cursor in cursors && error("Repeated pagination cursor; see saved API response")
        push!(cursors,cursor)
        state["cursor"] = cursor
        state["cursors"] = sort!(collect(cursors))
        state["capture"] = nothing
        state["next_index"] = 1
        checkpoint!(cp,state)
        sleep(1.5)
    end

    limit !== nothing && total() >= limit && println("Requested export limit reached.")
    n = rebuild_index(ctx.output)
    logevent(ctx,"export_complete"; counts=counts,index_records=n)
    # A normal intentional limit or feed exhaustion completes the job.
    # Future exports start a new feed traversal; resume is for interruptions.
    rm(cp;force=true)
    println("Export results: ",counts,"\nIndex records: ",n)
end

# -----------------------------------------------------------------------
# 9. MAIN WORKFLOW AND SETTINGS
# -----------------------------------------------------------------------
# Preserve the existing settings filename and original configuration keys.
# New options are optional and default to preserving existing local files.

function main()
    old = isfile(SETTINGS) ? jsondict(SETTINGS) : Dict{String,Any}()
    profile = ask("Personal Substack profile URL",get(old,"profile","https://substack.com/@brian-h-mathison-phd"))
    m = match(r"^https://(?:www\.)?substack\.com/@([\w.-]+)/?$",profile)
    m === nothing && error("Use https://substack.com/@yourhandle")
    handle = String(m.captures[1])
    a = ask("Start date (YYYY-MM-DD or all)",get(old,"start","all"))
    b = ask("End date (YYYY-MM-DD or all)",get(old,"end","all"))
    start,finish = dateoption(a),dateoption(b)
    start !== nothing && finish !== nothing && start > finish && error("Start after end")
    n = ask("Maximum Notes (positive integer or all)",get(old,"limit","10"))
    limit = lowercase(n) == "all" ? nothing : parse(Int,n)
    limit !== nothing && limit <= 0 && error("Limit must be positive")
    download = yes("Download images",get(old,"photos","n"))
    refresh = download && yes("Refresh previously downloaded image URLs (extra network requests)","n")
    overwrite = yes("Replace untracked or locally edited Markdown (backup first)","n")
    output = abspath(ask("Destination folder",get(old,"output",
        joinpath(get(ENV,"OneDrive",joinpath(homedir(),"OneDrive")),"All Things Toxic","Notes Archive"))))
    z = ask("Time zone",get(old,"zone","America/Los_Angeles"))
    zone = TimeZone(z)
    remember = yes("Remember settings")
    println("Profile: @$handle\nDestination: $output\nHTTP.jl: ",Base.pkgversion(HTTP))
    println("Existing Note files are preserved on conflict unless replacement was explicitly enabled.")
    yes("Proceed") || return

    mkpath(output)
    # A lock directory makes accidental concurrent runs fail immediately.
    # After power loss a stale lock may remain: remove it only after checking
    # no other exporter is running. It is intentionally not auto-deleted.
    lockdir = joinpath(output,".export_lock")
    mkdir(lockdir)
    run = string(uuid4())
    try
        mkpath(joinpath(output,"Logs"))
        ctx = (output=output,run=run,log=joinpath(output,"Logs","run_"*run*".jsonl"))
        logevent(ctx,"export_start"; profile=profile,time_zone=z,start=a,finish=b,
            limit=n,download=download,refresh=refresh,overwrite_local=overwrite)
        try
            p = getjson(ctx,"$BASE/user/$handle/public_profile";kind="profile").data
            lowercase(string(p["handle"])) == lowercase(handle) || error("Profile mismatch")
            uid = safeid(p["id"])
            println("Account: ",get(p,"name",handle)," (@$handle), ID: $uid")
            logevent(ctx,"profile_verified"; account_id=uid)
            config = Dict("profile"=>profile,"uid"=>uid,"start"=>a,"end"=>b,
                "limit"=>n,"photos"=>download,"refresh"=>refresh,"overwrite"=>overwrite,"zone"=>z,
                "exporter_version"=>VERSION)
            if remember
                writejson(SETTINGS,Dict("profile"=>profile,"start"=>a,"end"=>b,
                    "limit"=>n,"photos"=>(download ? "y" : "n"),"output"=>output,"zone"=>z))
            end
            runfeed(ctx,handle,uid,zone,start,finish,limit,download,refresh,overwrite,config)
        catch e
            logevent(ctx,"export_failed"; error=sprint(showerror,e))
            # Make already completed Notes searchable after an interruption.
            try
                rebuild_index(output)
            catch indexerror
                @warn "Could not rebuild partial index" exception=indexerror
            end
            rethrow()
        end
    finally
        rm(lockdir;force=true,recursive=true)
    end
end

# -----------------------------------------------------------------------
# 10. OFFLINE SELF-TESTS (NO NETWORK OR SUBSTACK ACCOUNT REQUIRED)
# -----------------------------------------------------------------------
# Run with --self-test before the first live export. Tests use a temporary
# directory; they never modify your actual archive or settings.

function selftest()
    @testset "Substack archive helpers" begin
        @test dateoption("all") === nothing
        @test dateoption("2026-12-23") == Date(2026,12,23)
        @test localdate("2026-12-23T03:42:15.123Z",TimeZone("America/Los_Angeles")) == Date(2026,12,22)
        @test localdate("2026-07-01T07:30:00Z",TimeZone("America/Los_Angeles")) == Date(2026,7,1)
        @test digest("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        @test_throws ErrorException safeid("../bad")
        @test !httpurl("javascript:alert(1)")
        @test_throws ErrorException imagehost("https://not-substack.example/a.png")
        @test image_signature(UInt8[0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a],"image/png")
        @test !image_signature(UInt8[0,1,2],"image/png")
        @test csvfield("a,b") == "\"a,b\""
        @test csvfield("=1+1") == "\"'=1+1\""
        note = Dict{String,Any}("id"=>123,"user_id"=>456,"date"=>"2026-12-23T03:42:15Z",
            "body"=>"Initial text","attachments"=>[
                Dict("type"=>"image","url"=>"https://substackcdn.com/test.png"),
                Dict("type"=>"image","url"=>"https://substackcdn.com/test.png")])
        @test length(images(note)) == 1
        doc = Dict("type"=>"doc","content"=>[Dict("type"=>"paragraph","content"=>[
            Dict("type"=>"text","text"=>"Bold","marks"=>[Dict("type"=>"bold")])])])
        @test bodytext(Dict("body_json"=>doc)).text == "**Bold**"
        mktempdir() do output
            ctx = (output=output,run="test",log=joinpath(output,"test.jsonl"))
            page = (capture="test-capture.json",retrieved="2026-12-23T04:00:00Z",hash=digest("test"))
            day = Date(2026,12,22)
            @test save_note(ctx,note,"test",day,false,false,false,page) == "added"
            @test save_note(ctx,note,"test",day,false,false,false,page) == "unchanged"
            md = joinpath(output,"Notes","note_123.md")
            note["body"] = "Revised text"
            @test save_note(ctx,note,"test",day,false,false,false,page) == "updated"
            open(md,"a") do io
                write(io,"\nMy private annotation")
            end
            localhash = filehash(md)
            note["body"] = "Another revision"
            @test save_note(ctx,note,"test",day,false,false,false,page) == "conflict"
            @test filehash(md) == localhash
            @test save_note(ctx,note,"test",day,false,false,true,page) == "updated"
            @test rebuild_index(output) == 1
            @test isfile(joinpath(output,"notes_index.csv"))
            @test length(JSON3.read(read(joinpath(output,"notes_index.json"),String))) == 1
            # Capture verification and corruption detection.
            bytes = collect(codeunits(JSON3.write(Dict("items"=>[]))))
            h = digest(bytes)
            immutablewrite(joinpath(output,"page.bin"),bytes)
            writejson(joinpath(output,"capture.json"),Dict("body_path"=>"page.bin",
                "body_sha256"=>h,"status"=>200,"retrieved_utc"=>page.retrieved))
            @test isempty(readcapture(output,"capture.json").data["items"])
            atomicwrite(joinpath(output,"page.bin"),"corruption")
            @test_throws ErrorException readcapture(output,"capture.json")
        end
    end
end

# -----------------------------------------------------------------------
# 11. ENTRY POINT
# -----------------------------------------------------------------------
# Guard permits the file to be included in another Julia program without
# starting an interactive export. The exit code signals terminal success
# or failure. The stack trace and persistent run log support debugging.

if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    try
        if "--self-test" in ARGS
            selftest()
        elseif isempty(ARGS)
            main()
        else
            error("Usage: julia export_notes_v2_annotated.jl [--self-test]")
        end
    catch e
        @error "Export stopped; archive may be incomplete" exception=(e,catch_backtrace())
        exit(1)
    end
end
