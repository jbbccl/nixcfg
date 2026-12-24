function ccb
	set -l before (df -BM --output=used /nix/store | tail -n1 | tr -d ' M')
	gc
	and sudo nix store optimise
	rm -rf ~/.cache/nix /tmp/nix-* 2>/dev/null
	sudo journalctl --vacuum-size=100M
	set -l after (df -BM --output=used /nix/store | tail -n1 | tr -d ' M')
	echo "freed(fs): "(math "$before - $after")" MiB"
end
