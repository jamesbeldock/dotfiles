# Nushell resolves its config dir before reading any config file, so
# XDG_CONFIG_HOME has to be set by the parent process. tmux sets it in
# default-command; this covers `nu` launched any other way.
# Respects an already-exported value.
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
