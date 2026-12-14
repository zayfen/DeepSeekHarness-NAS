#!/usr/bin/env bash
set -euo pipefail

BUILD_SPK="$(cd "$(dirname "$0")/../build/spk" && pwd)/pack-spk.sh"
SCRIPT_DIR="$(dirname "$BUILD_SPK")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
ASSEMBLE="$WORK/package"
TARGET="$ASSEMBLE/target"
APP_NAME=TestHarness
CFG_BRAND_VERSION_ORDER=dsh,npm
FPK_VERSION=0.2.3-rc.3
SPK_PROXY_PORT=30800
SPK_DSH_PORT=30801
SPK_CONTAINER_PORT=30802
export SYNOPKG_PKGNAME="$APP_NAME" SYNOPKG_PKGVAR="$WORK/data" SYNOPKG_TEMP_UPGRADE_FOLDER="$WORK/upgrade"
export SYNOPKG_PKG_STATUS=UPGRADE SYNOPKG_TEMP_LOGFILE="$WORK/hook.log"
export SPK_ROOT="$WORK/packages"
unset wizard_proxy_port wizard_dsh_port wizard_container_port wizard_delete_data
mkdir -p "$SPK_ROOT" "$ASSEMBLE/scripts" "$TARGET"/{apps/cli,bin,ui,var} "$SYNOPKG_TEMP_UPGRADE_FOLDER" "$WORK/bin"
ln -s "$ASSEMBLE" "$SPK_ROOT/$APP_NAME"
ln -s "$SYNOPKG_PKGVAR" "$ASSEMBLE/var"
ln -s "$(command -v node)" "$TARGET/bin/node"
printf '{"version":"%s"}\n' "$FPK_VERSION" > "$TARGET/apps/cli/package.json"
echo '{"version":"0.1.0"}' > "$TARGET/package.json"
echo '{"port":"30800"}' > "$TARGET/ui/config"
echo 'version="0.2.3-3003"' > "$ASSEMBLE/INFO"
sed -n '/^cat > ".*scripts\/installer" <</,/^# 门户图标 + 外层/p' "$BUILD_SPK" > "$WORK/generate.sh"
. "$WORK/generate.sh"
for script in installer start-stop-status; do
  sed -e "s|/var/packages|$SPK_ROOT|g" -e "s|/usr/local/bin|$WORK/bin|g" \
      -e "s|/usr/syno|$WORK/syno|g" -e "s|/usr/bin/dsh|$WORK/bin/dsh|g" \
      "$ASSEMBLE/scripts/$script" > "$WORK/replaced"
  cat "$WORK/replaced" > "$ASSEMBLE/scripts/$script"
done
for stub in chown userdel pgrep; do
  printf '#!/bin/sh\nexit 1\n' > "$WORK/bin/$stub"
done
printf '#!/bin/sh\necho "tcp 0 0 127.0.0.1:3181 LISTEN"\n' > "$WORK/bin/netstat"
chmod +x "$WORK/bin/"*
export PATH="$WORK/bin:$PATH"
mv "$ASSEMBLE/scripts/start-stop-status" "$WORK/service"
ln -s /usr/bin/true "$ASSEMBLE/scripts/start-stop-status"

hook() {
  sh "$ASSEMBLE/scripts/$1" || { cat "$SYNOPKG_TEMP_LOGFILE" >&2; return 1; }
}

prepare() {
  export SYNOPKG_TEMP_UPGRADE_FOLDER="$(mktemp -d "$WORK/upgrade/DSM.XXXXXX")"
  printf '{"version":"%s"}\n' "$1" > "$TARGET/apps/cli/package.json"
  hook preupgrade
}

finish() {
  printf '{"version":"%s"}\n' "$FPK_VERSION" > "$TARGET/apps/cli/package.json"
  hook postinst
  hook postupgrade
}

old="$SYNOPKG_PKGVAR/0.2.3-rc.2"
new="$SYNOPKG_PKGVAR/$FPK_VERSION"
mkdir -p "$old/.dsh"/{sessions,profiles,storages} "$SYNOPKG_PKGVAR/9.0.0/.dsh"
echo wrong > "$SYNOPKG_PKGVAR/9.0.0/.dsh/settings.yaml"
printf 'PROXY_PORT=3080\nDSH_PORT=3081\nCONTAINER_PORT=3082\n' > "$SYNOPKG_PKGVAR/9.0.0/ports"
echo session > "$old/.dsh/sessions/one"
echo plugin > "$old/.dsh/profiles/plugin"
echo storage > "$old/.dsh/storages/data"
echo custom > "$old/.dsh/settings.yaml"
echo hidden > "$old/.dsh/.anonymous-user-id"
echo sample > "$old/.dsh/.credentials.yaml"
chmod 644 "$old/.dsh/.credentials.yaml"
ln -s "$old/.dsh/profiles/plugin" "$old/.dsh/profiles/absolute"
ln -s "$SPK_ROOT/$APP_NAME/var/0.2.3-rc.2/.dsh/profiles/plugin" "$old/.dsh/profiles/package-link"
ln -s ../settings.yaml "$old/.dsh/profiles/relative"
touch "$old/old.pid" "$old/service.log"
printf 'PROXY_PORT=3180\nDSH_PORT=3181\nCONTAINER_PORT=3182\n' > "$old/ports"
prepare 0.2.3-rc.2
finish
for entry in sessions/one settings.yaml .credentials.yaml .anonymous-user-id profiles/plugin storages/data; do
  cmp "$old/.dsh/$entry" "$new/.dsh/$entry"
done
[[ ! -e "$new/old.pid" && ! -e "$new/service.log" ]]
[[ "$(readlink "$new/.dsh/profiles/relative")" == ../settings.yaml ]]
[[ "$(readlink "$new/.dsh/profiles/absolute")" == "$new/.dsh/profiles/plugin" ]]
[[ "$(readlink "$new/.dsh/profiles/package-link")" == "$new/.dsh/profiles/plugin" ]]
node - "$old" "$new" <<'NODE'
const fs = require('node:fs');
const assert = require('node:assert/strict');
const mode = dir => fs.statSync(dir + '/.dsh/.credentials.yaml').mode & 0o777;
assert.equal(mode(process.argv[2]), 0o644);
assert.equal(mode(process.argv[3]), 0o600);
NODE
grep -qx 'PROXY_PORT=3180' "$new/ports"
grep -qx 'CONTAINER_PORT=3182' "$new/ports"
grep -q '"3180"' "$TARGET/ui/config"
sh "$WORK/service" status
echo '✓ 精确迁移上版数据、权限、软链和端口'

echo modified > "$new/.dsh/settings.yaml"
echo PROXY_PORT=4100 > "$new/ports"
hook postupgrade
prepare 0.2.3-rc.2
finish
prepare "$FPK_VERSION"
finish
grep -qx modified "$new/.dsh/settings.yaml"
grep -qx PROXY_PORT=4100 "$new/ports"
wizard_delete_data=true hook preuninst
wizard_delete_data=true hook postuninst
grep -qx modified "$new/.dsh/settings.yaml"
echo '✓ 目标保护、同版本重试、升级卸载保护'

mv "$new" "$WORK/saved"
mkdir -p "$new/.dsh"
mkdir -p "$TARGET/node_modules/@deepseek-ai/dsh-client-ui-sidebar/lib"
printf 'function localBuildVersion() { return `0.2.3-rc.2` }\n' > "$TARGET/node_modules/@deepseek-ai/dsh-client-ui-sidebar/lib/client.js"
echo 'BRAND_VERSION_ORDER="npm,dsh"' > "$TARGET/start.sh"
prepare 9.0.0
echo 'BRAND_VERSION_ORDER="dsh,npm"' > "$TARGET/start.sh"
finish
grep -qx custom "$new/.dsh/settings.yaml"
mv "$new" "$WORK/from-npm"
mv "$TARGET/node_modules" "$WORK/old-modules"
mkdir -p "$new/.dsh"
prepare 0.2.3-rc.2
echo concurrent > "$new/.dsh/.keep"
finish
grep -qx concurrent "$new/.dsh/.keep"
[[ ! -e "$new/.dsh/sessions" ]]
mv "$new" "$WORK/concurrent"
mkdir -p "$new/.dsh"
ln -s "$WORK/saved/ports" "$new/ports"
if prepare 0.2.3-rc.2; then exit 1; fi
grep -q '迁移失败' "$SYNOPKG_TEMP_LOGFILE"
unlink "$new/ports"
mv "$old/ports" "$WORK/ports"
printf 'PROXY_PORT=3000\nPROXY_PORT=other\n' > "$old/ports"
if prepare 0.2.3-rc.2; then exit 1; fi
mv "$WORK/ports" "$old/ports"
if prepare '../unsafe'; then exit 1; fi
mv "$TARGET/apps/cli/package.json" "$WORK/cli.json"
mv "$TARGET/package.json" "$WORK/top.json"
if hook preupgrade; then exit 1; fi
mkfifo "$old/.dsh/uncopyable"
if prepare 0.2.3-rc.2; then exit 1; fi
[[ ! -e "$new/.dsh/settings.yaml" && ! -e "$new/ports" ]]
[[ -z "$(find "$SYNOPKG_PKGVAR" -name '.dsh-upgrade-*' -print)" ]]
unlink "$old/.dsh/uncopyable"
prepare 0.2.3-rc.2
wizard_proxy_port=4200 finish
grep -qx PROXY_PORT=4200 "$new/ports"
grep -qx DSH_PORT=3181 "$new/ports"
cmp "$old/.dsh/sessions/one" "$new/.dsh/sessions/one"
echo '✓ 无法识别版本或复制失败时安全中止，可重试'

mv "$new" "$WORK/restored"
SYNOPKG_PKG_STATUS=INSTALL hook postinst
[[ ! -e "$new/.dsh" ]]
grep -qx PROXY_PORT=30800 "$new/ports"
mkdir -p "$SYNOPKG_PKGVAR/0.2.1"
prepare 0.2.1
finish
[[ ! -e "$new/.dsh" ]]
echo '✓ 全新安装和无旧数据场景不扫其它目录'
