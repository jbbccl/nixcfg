function nix-shell --wraps nix-shell
	for arg in $argv
		switch $arg
			case --pure --run --command '--run=*' '--command=*'
				command nix-shell $argv
				return
		end
	end
	command nix-shell --command "exec fish" $argv
end
