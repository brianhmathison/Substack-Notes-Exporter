# Prepare the repository-local Julia environment, regardless of current folder.
# Pkg.instantiate creates a real Manifest.toml if one does not yet exist.
using Pkg
Pkg.activate(joinpath(@__DIR__, ".."))
Pkg.instantiate()
Pkg.status()
println("\nSetup complete. Run the self-tests before a live export.")
