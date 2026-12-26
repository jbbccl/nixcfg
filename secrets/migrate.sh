#!/usr/bin/env bash
set -euo pipefail

# Migrate a sops secrets directory (e.g. secrets/e or secrets/hjl) to:
#   api_keys.yaml  -> api_keys.env   (dotenv, key="")
#   ssh_keys.yaml  -> ssh_github.key (binary, key="")
#   token.yaml     -> secrets.yaml   (nested YAML: airports.{01,02}, easytier.{network_name,network_secret,peer_*})

dir="${1:-}"
if [[ -z "$dir" || ! -d "$dir" ]]; then
  echo "Usage: sudo bash secrets/migrate.sh <secrets/e|secrets/hjl>" >&2
  exit 1
fi
dir="${dir%/}"

export SOPS_AGE_KEY_FILE="${SOPS_AGE_KEY_FILE:-/root/.config/sops/age/keys.txt}"
if [[ ! -r "$SOPS_AGE_KEY_FILE" ]]; then
  echo "error: cannot read SOPS_AGE_KEY_FILE=$SOPS_AGE_KEY_FILE (run with sudo?)" >&2
  exit 1
fi

owner="$(stat -c '%u:%g' "$dir")"
tmpfiles=()
cleanup() {
  if ((${#tmpfiles[@]} > 0)); then
    rm -f -- "${tmpfiles[@]}"
  fi
}
trap cleanup EXIT

verify_decrypt() {
  sops -d --input-type "$2" --output-type "$2" "$1" >/dev/null
}

# 1) api_keys.yaml -> api_keys.env (dotenv)
if [[ -f "$dir/api_keys.yaml" ]]; then
  dst="$dir/api_keys.env"
  tmp="$(mktemp "${dir}/.migrate.XXXXXX")"; tmpfiles+=("$tmp")
  sops -d --extract '["api-key-env"]' "$dir/api_keys.yaml" \
    | sed 's/^export //' \
    | sops -e --input-type dotenv --output-type dotenv --filename-override "$dst" /dev/stdin \
    > "$tmp"
  verify_decrypt "$tmp" dotenv
  chown "$owner" "$tmp" && chmod 0644 "$tmp"
  mv "$tmp" "$dst"
  rm -f "$dir/api_keys.yaml"
  echo "migrated: $dir/api_keys.yaml -> $dst"
else
  echo "skip: $dir/api_keys.yaml not found"
fi

# 2) ssh_keys.yaml -> ssh_github.key (binary)
if [[ -f "$dir/ssh_keys.yaml" ]]; then
  dst="$dir/ssh_github.key"
  tmp="$(mktemp "${dir}/.migrate.XXXXXX")"; tmpfiles+=("$tmp")
  sops -d --extract '["github"]' "$dir/ssh_keys.yaml" \
    | sops -e --input-type binary --output-type binary --filename-override "$dst" /dev/stdin \
    > "$tmp"
  verify_decrypt "$tmp" binary
  chown "$owner" "$tmp" && chmod 0644 "$tmp"
  mv "$tmp" "$dst"
  rm -f "$dir/ssh_keys.yaml"
  echo "migrated: $dir/ssh_keys.yaml -> $dst"
else
  echo "skip: $dir/ssh_keys.yaml not found"
fi

# 3) token.yaml -> secrets.yaml (nested airports / easytier, drops dead keys & old comments)
if [[ -f "$dir/token.yaml" ]]; then
  dst="$dir/secrets.yaml"
  tmp="$(mktemp "${dir}/.migrate.XXXXXX")"; tmpfiles+=("$tmp")
  sops -d --output-type json "$dir/token.yaml" \
    | jq '
      if (has("airports") or has("easytier")) then . else
      (
        {
          airports: (
            { "01": .airport01URL, "02": .airport02URL }
            | with_entries(select(.value != null and .value != ""))
          ),
          easytier: (
            (
              { network_name: .easytier_network_name, network_secret: .easytier_network_secret }
              + (to_entries | map(select(.key | startswith("easytier_peer_")) | { key: (.key | sub("^easytier_"; "")), value }) | from_entries)
            )
            | with_entries(select(.value != null and .value != ""))
          )
        }
        | with_entries(select((.value | length) > 0))
      )
      end
    ' \
    | sops -e --input-type json --output-type yaml --filename-override "$dst" /dev/stdin \
    > "$tmp"
  verify_decrypt "$tmp" yaml
  chown "$owner" "$tmp" && chmod 0644 "$tmp"
  mv "$tmp" "$dst"
  rm -f "$dir/token.yaml"
  echo "migrated: $dir/token.yaml -> $dst (nested airports/easytier)"
else
  echo "skip: $dir/token.yaml not found"
fi
