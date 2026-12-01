#!/bin/bash
# Builds archi.exe and refreshes the downloadable copy in dist/.
# Works on macOS, Linux or Windows: the .NET SDK cross-builds for win-x64.
set -euo pipefail
cd "$(dirname "$0")"

dotnet publish archi.csproj -c Release -r win-x64 \
  --self-contained true -p:PublishSingleFile=true -o publish

mkdir -p ../dist
cp publish/archi.exe ../dist/archi.exe

echo
echo "Built $(cd publish && pwd)/archi.exe"
du -h publish/archi.exe
