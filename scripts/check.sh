#!/usr/bin/env bash
# Checks the package the way the release does: installs its dependencies, then formatting, strict types and a build.
set -euo pipefail
cd "$(dirname "$0")/.."

DEFS=".cache/globalTypes.d.luau"
if [ ! -f "$DEFS" ]; then
	mkdir -p .cache
	curl -fsSL -o "$DEFS" https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.None.d.luau
fi

wally install
rojo sourcemap dev.project.json --output sourcemap.json
if [ -d Packages ]; then
	wally-package-types --sourcemap sourcemap.json Packages/
fi

stylua --check src
luau-lsp analyze \
	--flag:LuauSolverV2=true \
	--platform=roblox \
	--definitions=@roblox="$DEFS" \
	--sourcemap=sourcemap.json \
	src
rojo build default.project.json --output .cache/package.rbxm
echo "ok"
