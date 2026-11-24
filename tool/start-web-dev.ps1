$ErrorActionPreference = "Stop"

# Serve the already-built web bundle on http://127.0.0.1:8080
# The bundle's runtime_config.json must point at the proxy (default http://127.0.0.1:8099/).

$root = Split-Path -Parent $PSScriptRoot
$webRoot = Join-Path $root "build\web"

if (-not (Test-Path (Join-Path $webRoot "index.html"))) {
    Write-Error "Missing build\web. Run: flutter build web --release"
}

Set-Location $webRoot
python -m http.server 8080 --bind 127.0.0.1
