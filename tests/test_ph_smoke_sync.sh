#!/usr/bin/env bash
# ph-smoke's sync (nightly ph-smoke-rsync-delete-1): stale files leave the build dir, PH-only files stay, nothing outside it
# is touched, and a wrong source is refused. PH is a local directory: rsync and ssh are stubs, the copy is real rsync.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
root=$(mktemp -d); trap 'rm -rf "$root"' EXIT
fail=0
ck() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
mkdir -p "$root/bin" "$root/ph/city-devdb" "$root/src/src/app"
cat > "$root/bin/rsync" <<STUB
#!/usr/bin/env bash
a=()
for x in "\$@"; do
  case \$x in --rsync-path=*) continue;; ph-tmc-dev:/home/core/smoke/city-devdb/) x=$root/ph/city-devdb/;; esac
  a+=("\$x")
done
echo run >> $root/rsyncs
exec $(command -v rsync) "\${a[@]}"
STUB
printf '#!/bin/sh\ncat >/dev/null\n' > "$root/bin/ssh"
chmod +x "$root/bin/"*
run() { env PATH="$root/bin:$PATH" NIGHTLY_ENV_FILE=/nonexistent DEVDB_HOST=db SMOKE_SRC="$1" bash "$here/bin/ph-smoke" claude >"$root/out" 2>&1; }
s=$root/src d=$root/ph/city-devdb
echo '{}' > "$s/package.json"; echo a > "$s/src/app/page.tsx"
mkdir -p "$d/scripts" "$d/prisma/generated" "$d/public/seedmedia" "$d/node_modules" "$d/.next-claude" "$d/secrets"
for f in scripts/retired.ts prisma/generated/c.ts public/seedmedia/m.png next-env.d.ts node_modules/n .next-claude/x .env secrets/npmrc; do echo x > "$d/$f"; done
echo x > "$root/ph/outside"
run "$s"; rc=$?
ck "sync runs (rc $rc)" '[ $rc = 0 ] && [ -f "$d/src/app/page.tsx" ]'
ck "retired file deleted" '[ ! -e "$d/scripts/retired.ts" ]'
ck "PH-only files kept" '[ -f "$d/prisma/generated/c.ts" -a -f "$d/public/seedmedia/m.png" -a -f "$d/next-env.d.ts" -a -f "$d/node_modules/n" -a -f "$d/.next-claude/x" -a -f "$d/.env" -a -f "$d/secrets/npmrc" ]'
ck "nothing outside the build dir touched" '[ -f "$root/ph/outside" ]'
mkdir -p "$s/prisma/generated"; echo n > "$s/prisma/generated/new.ts"
run "$s"
ck "generated files follow the source when it has them" '[ ! -e "$d/prisma/generated/c.ts" ] && [ -f "$d/prisma/generated/new.ts" ]'
mkdir -p "$root/empty"; rm "$root/rsyncs"
for bad in "$root/empty" "$root/missing" /; do
  run "$bad"; rc=$?
  ck "source $bad refused, no rsync" '[ $rc = 2 ] && [ ! -e "$root/rsyncs" ] && [ -f "$d/src/app/page.tsx" ]'
done
# Unset or empty SMOKE_SRC: no default checkout, nothing synced.
for how in "-u SMOKE_SRC" "SMOKE_SRC="; do
  env $how PATH="$root/bin:$PATH" NIGHTLY_ENV_FILE=/nonexistent DEVDB_HOST=db bash "$here/bin/ph-smoke" claude >"$root/out" 2>&1; rc=$?
  ck "env $how refused, no rsync" '[ $rc != 0 ] && grep -q "set SMOKE_SRC to a current checkout" "$root/out" && [ ! -e "$root/rsyncs" ] && [ -f "$d/src/app/page.tsx" ]'
done
exit $fail
