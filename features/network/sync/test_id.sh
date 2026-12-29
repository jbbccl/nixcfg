#!/usr/bin/env bash
set -euo pipefail

script=$(realpath "$(dirname "$0")/id.sh")
repo=$(git -C "${script%/*}" rev-parse --show-toplevel)
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"

for cmd in syncthing openssl sops age-keygen jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    extra=$(nix eval --offline --no-write-lock-file --raw "$repo#nixosConfigurations.lap.pkgs" \
      --apply 'p: p.lib.makeBinPath [p.syncthing p.openssl p.sops p.age p.jq]')
    export PATH="$extra:$PATH"
    break
  fi
done

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" SOPS_AGE_KEY_FILE="$tmp/age.key"
export STCONFDIR="$HOME/.local/state/syncthing"
unset STDATADIR
host=$(< /proc/sys/kernel/hostname)
dest="secrets/$(id -un)/syncthing-$host"
dir="$STCONFDIR"
mkdir -p "$XDG_RUNTIME_DIR" "$dir" "$tmp/repo/${dest%/*}"
cd "$tmp/repo"
git init -q
age-keygen -o "$SOPS_AGE_KEY_FILE" 2>/dev/null
printf "creation_rules:\n  - path_regex: '^%s\\.key$'\n    age: %s\n" "$dest" "$(age-keygen -y "$SOPS_AGE_KEY_FILE")" > .sops.yaml

# 1. Fresh generation stages .key and .pem (with # <device-id> header) without leaving temp/local keys
bash -euo pipefail "$script"
[[ -z $(ls -A "$XDG_RUNTIME_DIR") && ! -e $dir/key.pem ]]
expected_staged=$(printf '%s\n' "$dest.key" "$dest.pem")
[[ $(git diff --cached --name-only) == "$expected_staged" ]]

# 2. Unstaging files and re-running re-stages them (fixes silent Flake invisibility)
git reset -q
[[ -z $(git diff --cached --name-only) ]]
bash -euo pipefail "$script"
[[ $(git diff --cached --name-only) == "$expected_staged" ]]

# 3. Saved PEM (with # <id> header copied to cert.pem) + decrypted SOPS key match and stay idempotent
cp "$dest.pem" "$dir/cert.pem"
sops decrypt --input-type binary --output-type binary "$dest.key" > "$dir/key.pem"
id=$(env -u STCONFDIR syncthing --home="$dir" device-id)
[[ $(head -n 1 "$dest.pem") == "# $id" ]]
export TEST_HOST="$host" TEST_SECRETS="$PWD/${dest%/*}"
eval_out=$(nix eval --offline --no-write-lock-file --impure --raw "$repo#nixosConfigurations.lap" \
  --apply 'h: let
    self = h._module.specialArgs.self;
    host = builtins.getEnv "TEST_HOST";
    c = (self.lib.mkSystem host [
      self.nixosModules.common
      {
        features.sync = {
          enable = true;
          peers.pc = { id = "PA7T43O-M7HCA3I-A2P7Y5Z-E2IS4GO-36CMFE5-AH7CSKN-6EUNQQ2-BPLLHAB"; address = "192.0.2.1"; };
          shares.w = { path = "w"; hosts = [host "pc"]; };
        };
        secrets.path = builtins.getEnv "TEST_SECRETS";
      }
    ]).config;
  in "${c.features.sync.deviceId}|${c.services.syncthing.cert}"')
[[ ${eval_out%%|*} == "$id" && ${eval_out#*|} == /nix/store/* ]]
bash -euo pipefail "$script"
git diff --exit-code --quiet

# 4. Plaintext (non-SOPS) .key is rejected and unstaged/untouched
cp "$dest.key" "$tmp/saved.key"
cp "$dest.pem" "$tmp/saved.pem"
git reset -q
printf -- '-----BEGIN PRIVATE KEY-----\nfake\n' > "$dest.key"
if bash -euo pipefail "$script" 2>/dev/null; then exit 1; fi
[[ -z $(git diff --cached --name-only) ]]

# 5. Half-identity (.pem without .key) is rejected
rm -f "$dest.key"
if bash -euo pipefail "$script" 2>/dev/null; then exit 1; fi
[[ ! -e $dest.key ]]

# Reject extra content on both staging paths.
cp "$tmp/saved.key" "$dest.key"
cat "$dir/key.pem" >> "$dest.pem"
mv "$dir" "$tmp/local"
if bash -euo pipefail "$script" 2>/dev/null; then exit 1; fi
[[ -z $(git diff --cached --name-only) ]]
mv "$tmp/local" "$dir"
rm "$dest.key" "$dest.pem"
cat "$dir/key.pem" >> "$dir/cert.pem"
if bash -euo pipefail "$script" 2>/dev/null; then exit 1; fi
[[ -z $(git diff --cached --name-only) && ! -e $dest.pem && ! -e $dest.key ]]
cp "$tmp/saved.pem" "$dir/cert.pem"

# 6. Adopting existing local ~/.local/state/syncthing/{cert.pem,key.pem}
sed -i '1{/^# /d}' "$dir/cert.pem"
bash -euo pipefail "$script"
[[ $(head -n 1 "$dest.pem") == "# $id" ]]
sed '1d' "$dest.pem" | cmp - "$dir/cert.pem"
sops decrypt --input-type binary --output-type binary "$dest.key" | cmp - "$dir/key.pem"
[[ $(git diff --cached --name-only) == "$expected_staged" ]]

# 7. Mismatched local cert vs repo cert is rejected
env -u STCONFDIR syncthing generate --home="$tmp/other" >/dev/null 2>&1
cp "$tmp/other/cert.pem" "$dir/cert.pem"
cp "$tmp/other/key.pem" "$dir/key.pem"
if bash -euo pipefail "$script" 2>/dev/null; then exit 1; fi
