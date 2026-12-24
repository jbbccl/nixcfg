if status is-interactive
	set fish_greeting
	fish_config theme choose --color-theme=dark "Catppuccin Macchiato"
	alias sd=sudo
	alias nv=nvim
	alias docker=podman
	alias pd=podman
	alias db=distrobox
	alias hh="hermes --tui"
	alias ns="sudo nixos-rebuild switch --flake"
	alias nb="sudo nixos-rebuild boot --flake"
end

function gc --description "Clean old Nix generations and report extra GC roots"
	set -l opt $argv
	test (count $opt) -eq 0; and set opt -d

	sudo -v; or return 1
	nix-collect-garbage $opt
	and sudo nix-collect-garbage $opt; or return $status

	set -l stale_builds (sudo find /nix/var/nix/builds -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)
	if test (count $stale_builds) -gt 0
		if contains -- --dry-run $opt
			set -l builds_size (sudo du -sh /nix/var/nix/builds 2>/dev/null | cut -f1)
			echo "would clean /nix/var/nix/builds/ ($builds_size)"
		else if pgrep -G nixbld >/dev/null 2>&1
			echo "skip /nix/var/nix/builds/ (active nix build detected)"
		else
			sudo find /nix/var/nix/builds -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
			and echo "cleaned /nix/var/nix/builds/"
		end
	end

	set -l extra_roots
	for link in /nix/var/nix/gcroots/auto/*
		set -l target (readlink "$link")
		switch "$target"
			case "/nix/var/nix/profiles/system-*-link" "*/home-manager/gcroots/current-home" "*/.cache/nix/flake-registry.json"
				continue
		end
		set -a extra_roots "$target"
	end

	if test (count $extra_roots) -gt 0
		echo "extra GC roots:"
		for target in $extra_roots
			if sudo test -e "$target"
				set -l size (sudo nix path-info -Sh "$target" 2>/dev/null | awk '{print $2 " " $3}')
				test -n "$size"; and printf "  %-10s %s\n" "$size" "$target"; or echo "  $target"
			else
				echo "  (dangling) $target"
			end
		end
	end

	df -h /nix/store | awk 'NR==2 {printf "disk (/nix/store): used %s / %s (avail %s)\n", $3, $2, $4}'
end

function ccb
	set -l before (df -BM --output=used /nix/store | tail -n1 | tr -d ' M')
	gc
	and sudo nix store optimise
	rm -rf ~/.cache/nix /tmp/nix-* 2>/dev/null
	sudo journalctl --vacuum-size=100M
	set -l after (df -BM --output=used /nix/store | tail -n1 | tr -d ' M')
	echo "freed(fs): "(math "$before - $after")" MiB"
end