function nix-shell --wraps nix-shell
	command nix-shell --command "exec fish" $argv
end
