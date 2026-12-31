# Use the same built-in offline tests provided by the annotated exporter.
# Including the script defines its functions without launching main().
include(joinpath(@__DIR__, "..", "export_notes_v2_annotated.jl"))
selftest()
