# Useful zsh functions for network related stuff

# Connect/ssh to remote host using tmux and mosh if possible.
function remotelogin() {
    emulate -L zsh -o extendedglob
    local USAGE="Usage: $0 [-h|--help] [-s SESSION] [-t TERMINAL] DESTINATION
Connect to remote host at DESTINATION using mosh (preferred) or autossh if available, otherwise plain ssh,
and attach to or create a new tmux session if possible.

Arguments:
  -h/--help:   show this message.
  -s SESSION:  use SESSION as the tmux session name to attach to.
               If SESSION is not supplied, then for tmux versions >= 3.1 it tries joining the most recently used session,
               and for versions < 3.1 it tries session 0. If no such session exists it is created.
  -t TERMINAL: specify a preferred value of \$TERM to try to use on the server pty. If it can't be found in the server's
               terminfo database, then the local value of \$TERM will be tried, followed by xterm-256color then xterm.
               When mosh-server is found this argument is ignored.
  DESTINATION: is a destination accepted by ssh. Either [user@]hostname or a URI of the form ssh://[user@]hostname[:port]."
    local -A opts
    zparseopts -D -A opts s: t: h -help || { print -ru2 -- $USAGE; return 1 }
    if (( $+opts[-h] || $+opts[--help] )); then print -r -- $USAGE; return 0; fi
    if [[ $opts[-s] == -* || $opts[-t] == -* ]] || (($#!=1)); then print -ru2 -- $USAGE; return 1; fi
    # probe remote host to see what commands & terminal type we can use
    local out # local statement must come before the assignment so the error is caught if it can't connect
    out=$(ssh -q -- $1 'command -v mosh-server; tmux -V 2>/dev/null
        find /etc/terminfo /usr/share/terminfo /lib/terminfo -type f -o -type l 2>/dev/null
        exit 0') || { print -ru2 -- "$0: unable to connect to $1"; return 1 }
    local -a cmdprobe=("${(f)out}")
    local trymosh=${(M)cmdprobe:#*/mosh-server}
    local tmuxver=${${(M)cmdprobe:#tmux *}#tmux }
    local -a terminals=(${${(M)cmdprobe:#/*terminfo/*}:t})
    local t bestterm=xterm
    for t in $opts[-t] $TERM xterm-256color; do # empty -t is dropped
        if (( ${terminals[(Ie)$t]} )); then bestterm=$t; break; fi
    done
    # build the command line    
    local -a logincmd
    if [[ -n $trymosh ]]; then
	logincmd=(mosh --no-ssh-pty) # mosh chooses TERM for the remote host itself
    elif (( $+commands[autossh] )); then
	logincmd=(autossh -M 0 -o ServerAliveInterval=30 -o ServerAliveCountMax=3)
    else
	logincmd=(ssh)
    fi
    if [[ -n $tmuxver && -z $TMUX && -z $trymosh ]]; then
	logincmd+=(-t); # this must come before adding --, but not for mosh
    fi
    logincmd+=(-- $1)
    local -a remote
    if [[ -n $tmuxver && -z $TMUX ]]; then
	autoload -Uz is-at-least
	if is-at-least 3.1 $tmuxver; then
	    remote=(tmux new-session -A ${opts[-s]:+-s} $opts[-s])
	elif is-at-least 1.8 ${tmuxver}; then
	    # older versions of tmux will create a new session unless a name is supplied
	    remote=(tmux new-session -A -s ${opts[-s]:-0})
	else # even older versions don't have the -A flag for new-session
	    remote=(sh -c 'tmux attach-session -t "$1" || tmux new-session -s "$1"' sh ${opts[-s]:-0})
	fi
    fi
    # run the command line (can't put TERM assignment in logincmd)
    if [[ -n $trymosh ]]; then
	"${logincmd[@]}" "${remote[@]}"
    else
	TERM=$bestterm "${logincmd[@]}" ${(qq)remote[@]}
    fi
}
# complete hostnames in ~/.ssh/config
compdef 'compadd -- $(sed -n "/^Host \+[0-9a-zA-Z]/{s/Host \+\(.*\)/\1/p}" ~/.ssh/config)' remotelogin

# Login to first destination in list that's available
function tryhosts() {
    emulate -L zsh -o extendedglob
    local USAGE="$0 DESTINATION...
Try logging in to each DESTINATION in turn until success.
Each DESTINATION is a destination accepted by ssh. Either [user@]hostname or a URI of the form ssh://[user@]hostname[:port]."
    local dest host hostname port
    for dest in "$@"; do
        host=${${dest##*@}[(ws/:/)1]}
	hostname="${$(ssh -G $host|grep '^hostname ')#hostname }"
        if [[ $dest == *:[0-9]# ]]; then
	    port=${${dest##*@}[(ws/:/)2]}
	else
	    port="${$(ssh -G $host|grep '^port [0-9]\+')##port }"
	fi
        if nc -v -w 1 -z $hostname $port; then
            remotelogin $dest && break
        fi
    done
}
compdef 'compadd -- $(sed -n "/^Host \+[0-9a-zA-Z]/{s/Host \+\(.*\)/\1/p}" ~/.ssh/config)' tryhosts
