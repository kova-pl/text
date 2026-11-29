#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
compiler=$(command -v -- "${KEELC:-keelc}")
compiler=$(cd -- "$(dirname -- "$compiler")" && pwd)/$(basename -- "$compiler")
toolchain_root=$(cd -- "$(dirname -- "$compiler")/.." && pwd)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/keel-text-store.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

mkdir "$scratch/project" "$scratch/tmp"
(
    cd -- "$repo"
    tar -cf - keel.mod x/text/doc x/text/rules x/text/store tests/store
) | tar -xf - -C "$scratch/project"

# A source build of Keel does not install external x packages. Expose the
# local adapters in the scratch project so keelc can use its own standard library.
if [[ ! -f "$toolchain_root/x/sqlite/sqlite.keel" || ! -f "$toolchain_root/x/sql/sql.keel" ]]; then
    data_root=${KEEL_DATA_ROOT:-"$toolchain_root/../keel-data"}
    if [[ ! -f "$data_root/x/sqlite/sqlite.keel" || ! -f "$data_root/x/sql/sql.keel" ]]; then
        printf '%s\n' 'Set KEEL_DATA_ROOT to a keel-data checkout containing x/sqlite and x/sql.' >&2
        exit 1
    fi
    data_root=$(cd -- "$data_root" && pwd)
    ln -s -- "$data_root/x/sqlite" "$data_root/x/sql" "$scratch/project/x/"
    if [[ -f "$data_root/x/columnar/columnar.keel" ]]; then
        ln -s -- "$data_root/x/columnar" "$scratch/project/x/"
    fi
fi

cd -- "$scratch/project"
export TMPDIR="$scratch/tmp"
export KEEL_CACHE_DIR="$scratch/cache"
export KEEL_LOCAL_CACHE_DIR="$scratch/local-cache"
export KEEL_GLOBAL_CACHE_DIR="$scratch/global-cache"

for file in x/text/store/*.keel tests/store/*.keel; do
    printf 'Checking %s\n' "$file"
    "$compiler" check "$file"
done

for file in tests/store/*_test.keel; do
    "$compiler" test "$file"
    "$compiler" test "$file" --sanitize=mem
done

"$compiler" run tests/store/smoke.keel
"$compiler" run tests/store/smoke.keel --sanitize=mem
