if (( EUID == 0 )); then
  echo "请用实际同步用户运行，不要用 sudo" >&2
  exit 1
fi

umask 077
host=$(< /proc/sys/kernel/hostname)
dest="secrets/$(id -un)/syncthing-$host"
dir="${STCONFDIR:-$HOME/.local/state/syncthing}"
unset STCONFDIR STDATADIR
if [[ ! -f .sops.yaml || ! -d ${dest%/*} || ! $host =~ ^[a-zA-Z0-9][a-zA-Z0-9-]*$ ]]; then
  echo "请在配置仓库根目录运行，检查主机名和用户密钥目录" >&2
  exit 1
fi

tmp=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/sync-id.XXXXXXXX")
stage=""
trap 'rm -rf -- "$tmp" ${stage:+"$stage"}' EXIT

check_cert() {
  local file=$1 header
  header=$(head -n 1 "$file")
  if [[ $header =~ ^#\ [A-Z2-7]{7}(-[A-Z2-7]{7}){7}$ ]]; then
    printf '%s\n' "$header" > "$tmp/check.pem"
  elif [[ $file == "$dest.pem" ]]; then
    echo "$file 证书头格式无效" >&2
    exit 1
  else
    : > "$tmp/check.pem"
  fi
  openssl x509 -in "$file" -out "$tmp/body.pem"
  cat "$tmp/body.pem" >> "$tmp/check.pem"
  if ! cmp -s "$file" "$tmp/check.pem"; then
    echo "$file 必须只包含单个规范 PEM 证书" >&2
    exit 1
  fi
}

if [[ -e $dest.pem || -e $dest.key || -L $dest.pem || -L $dest.key ]]; then
  if [[ ! -f $dest.key || ! -s $dest.key || ! -f $dest.pem || -L $dest.key || -L $dest.pem ]]; then
    echo "$dest 已有不完整身份文件，拒绝覆盖" >&2
    exit 1
  fi
  if ! jq -e '.sops and (.data | type == "string" and startswith("ENC["))' "$dest.key" >/dev/null 2>&1; then
    echo "$dest.key 不是有效的 SOPS 加密文件" >&2
    exit 1
  fi
  check_cert "$dest.pem"
fi

if [[ ! -e $dir/cert.pem && ! -e $dir/key.pem && ! -L $dir/cert.pem && ! -L $dir/key.pem ]]; then
  if [[ -f $dest.pem ]]; then
    git add -- "$dest.pem" "$dest.key"
    exit 0
  fi
  dir="$tmp/gen"
  syncthing generate --home="$dir" >&2
fi

for path in "$dir/cert.pem" "$dir/key.pem"; do
  if [[ ! -f $path || ! -s $path || -L $path ]]; then
    echo "设备身份不完整，请先检查 $dir" >&2
    exit 1
  fi
done

id=$(syncthing --home="$dir" device-id)
check_cert "$dir/cert.pem"
if [[ -e $dest.pem ]]; then
  if [[ $(head -n 1 "$dest.pem") != "# $id" ]] || ! sed '1d' "$dest.pem" | cmp -s - "$tmp/body.pem"; then
    echo "$dest.pem 与本机 $dir 身份不一致" >&2
    exit 1
  fi
  git add -- "$dest.pem" "$dest.key"
  exit 0
fi

stage=$(mktemp -d "${dest%/*}/.sync-id.XXXXXXXX")
{ printf '# %s\n' "$id"; cat "$tmp/body.pem"; } > "$stage/pem"
sops --config .sops.yaml encrypt --input-type binary --output-type binary \
  --filename-override "$dest.key" "$dir/key.pem" > "$stage/key"
chmod 644 "$stage/pem" "$stage/key"
ln -T "$stage/key" "$dest.key"
if ! ln -T "$stage/pem" "$dest.pem"; then
  [[ $stage/key -ef $dest.key ]] && unlink "$dest.key"
  exit 1
fi
git add -- "$dest.pem" "$dest.key"
