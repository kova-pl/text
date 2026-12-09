#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
compiler_cmd="${KOVA_BIN:-${KEELC:-kova}}"
if [[ "$compiler_cmd" == */* ]]; then
    compiler=$(cd -- "$(dirname -- "$compiler_cmd")" && pwd)/$(basename -- "$compiler_cmd")
else
    compiler=$(command -v -- "$compiler_cmd")
fi
toolchain_root=$(cd -- "$(dirname -- "$compiler")/.." && pwd)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/kova-text-store.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

mkdir "$scratch/project" "$scratch/tmp"
(
    cd -- "$repo"
    tar -cf - mod.kova x/text/doc x/text/rules x/text/store tests/store
) | tar -xf - -C "$scratch/project"

# Expose standalone x/sqlite and x/sql packages from kova-pl/data when not bundled in SDK.
has_bundled_sql=0
if [[ ( -f "$toolchain_root/x/sqlite/sqlite.kova" || -f "$toolchain_root/x/sqlite/sqlite.keel" ) &&       ( -f "$toolchain_root/x/sql/sql.kova" || -f "$toolchain_root/x/sql/sql.keel" ) ]]; then
    has_bundled_sql=1
fi
if [[ "$has_bundled_sql" -eq 0 ]]; then
    data_root="${KOVA_DATA_ROOT:-${KEEL_DATA_ROOT:-}}"
    if [[ -z "$data_root" ]]; then
        for cand in "$repo/../data" "$repo/../kova-data" "$toolchain_root/../data" "$toolchain_root/../kova-data"; do
            if [[ -d "$cand/x/sqlite" && -d "$cand/x/sql" ]]; then
                data_root="$cand"
                break
            fi
        done
    fi
    if [[ -z "$data_root" || ! -d "$data_root/x/sqlite" || ! -d "$data_root/x/sql" ]]; then
        printf '%s\n' 'Set KOVA_DATA_ROOT to a kova-pl/data checkout containing x/sqlite and x/sql.' >&2
        exit 1
    fi
    data_root=$(cd -- "$data_root" && pwd)
    cp -R "$data_root/x/sqlite" "$data_root/x/sql" "$scratch/project/x/"
    if [[ -d "$data_root/x/columnar" ]]; then
        cp -R "$data_root/x/columnar" "$scratch/project/x/"
    fi
fi

# Stage .keel module aliases in temporary scratch until Stage-1 loader resolves .kova imports directly.
while IFS= read -r -d '' src; do
    compat="${src%.kova}.keel"
    [[ -e "$compat" ]] || cp "$src" "$compat"
done < <(find "$scratch/project" -type f -name '*.kova' ! -name 'mod.kova' -print0)

export TMPDIR="$scratch/tmp"
export KOVA_CACHE_DIR="$scratch/cache"
export KEEL_CACHE_DIR="$scratch/cache"
export KEEL_CGU_COUNT=1

kova_libc_flags=()
if [[ $(uname -s) == Linux ]]; then
    kova_libc_flags+=(--libc=gnu)
fi

cd -- "$scratch/project"
"$compiler" test "${kova_libc_flags[@]}" tests/store/persistence_test.kova
"$compiler" test "${kova_libc_flags[@]}" tests/store/search_test.kova
"$compiler" test "${kova_libc_flags[@]}" tests/store/backup_test.kova
"$compiler" run "${kova_libc_flags[@]}" tests/store/smoke.kova
