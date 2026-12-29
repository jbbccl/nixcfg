#!/usr/bin/env bash
set -euo pipefail

script=$(realpath "$(dirname "$0")/id.sh")
repo=$(git -C "${script%/*}" rev-parse --show-toplevel)
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" SOPS_AGE_KEY_FILE="$tmp/age.key"
host=$(< /proc/sys/kernel/hostname)
dest="secrets/$(id -un)/syncthing-$host"
dir="$HOME/.local/state/syncctl/syncthing"
mkdir -p "$XDG_RUNTIME_DIR" "$dir" "$tmp/repo/${dest%/*}"
cd "$tmp/repo"
git init -q
age-keygen -o "$SOPS_AGE_KEY_FILE" 2>/dev/null
printf 'creation_rules:\n  - path_regex: "^%s.key$"\n    age: %s\n' "$dest" "$(age-keygen -y "$SOPS_AGE_KEY_FILE")" > .sops.yaml

bash -euo pipefail "$script"
[[ -z $(ls -A "$XDG_RUNTIME_DIR") && ! -e $dir/key.pem ]]
[[ $(git diff --cached --name-only) == "$(printf '%s\n' "$dest.crt" "$dest.key")" ]]
bash -euo pipefail "$script"
openssl x509 -inform DER -in "$dest.crt" -out "$dir/cert.pem"
sops decrypt --input-type binary --output-type binary "$dest.key" > "$dir/key.pem"
id=$(syncthing --home="$dir" device-id)
export TEST_HOST="$host" TEST_SECRETS="$PWD/${dest%/*}"
actual=$(nix eval --offline --no-write-lock-file --impure --raw "$repo#nixosConfigurations.lap" \
  --apply 'h: let self = h._module.specialArgs.self; in
    (self.lib.mkSystem (builtins.getEnv "TEST_HOST") [
      self.nixosModules.common
      { features.sync.enable = true; secrets.path = builtins.getEnv "TEST_SECRETS"; }
    ]).config.features.sync.deviceId')
[[ $actual == "$id" ]]
bash -euo pipefail "$script"
git diff --exit-code --quiet

mv "$dest.key" "$tmp/saved.key"
if bash -euo pipefail "$script" 2>/dev/null; then exit 1; fi
[[ ! -e $dest.key ]]
mv "$dest.crt" "$tmp/saved.crt"
bash -euo pipefail "$script"
cmp "$dest.crt" "$tmp/saved.crt"
sops decrypt --input-type binary --output-type binary "$dest.key" | cmp - "$dir/key.pem"
