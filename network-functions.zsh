# Useful zsh functions for network related stuff

# Connect/ssh to remote host using tmux and mosh if possible.
function remotesession() {
    emulate -L zsh -o extendedglob
    if (( ${argv[(I)-h|--help]} )) || (($#<1)) || (($#>3)); then
	print -- "Usage: remotesession HOST [PORT] [TERMINAL]
Connect to remote HOST at PORT (default 22) using mosh (preferred) or autossh if available, otherwise plain ssh.
If tmux is available on the remote HOST then attach to or start a new tmux session.
Try to choose the best value for \$TERM on the remost HOST, or use TERMINAL argument if given."
	return 1
    fi
    local port
    if [[ $2 == [0-9]## ]]; then port=$2; else port=22; [[ -n $2 ]] && argv[3]=$2; fi
    local trytmux="$(ssh -q -p $port $1 'command -v tmux')"
    local trymosh="$(ssh -q -p $port $1 'command -v mosh-server')"
    local tryautossh="$(command -v autossh)"
    local -a sshcmd
    if [[ -n $tryautossh ]]; then
	sshcmd=(autossh -M 0 -o ServerAliveInterval=30 -o ServerAliveCountMax=3)
    else
	sshcmd=(ssh)
    fi
    local -a terminals=(${$(ssh -q -p $port $1 'find /usr/share/terminfo /lib/terminfo -type f 2>/dev/null' 2>/dev/null)##*/})
    local bestterm="${terminals[(r)${3}]:-${terminals[(r)${TERM}]:-${terminals[(r)xterm-256color]:-xterm}}}"
    if [[ -n $trytmux && -z $TMUX ]]; then
        if [[ "$(ssh -q -p $port $1 tmux list-sessions 2>/dev/null)" =~ windows ]]; then
            if [[ -n $trymosh ]]; then
                TERM=$bestterm mosh --no-ssh-pty --ssh="ssh -p $port" $1 tmux attach
            else
                TERM=$bestterm ${sshcmd[@]} -p $port $1 -t tmux attach
            fi
        else
            if [[ -n $trymosh ]]; then
                TERM=$bestterm mosh --no-ssh-pty --ssh="ssh -p $port" $1 tmux new
            else
                TERM=$bestterm ${sshcmd[@]} -p $port $1 -t tmux new
            fi
        fi
    else
        if [[ -n $trymosh ]]; then
            TERM=$bestterm mosh --no-ssh-pty --ssh="ssh -p $port" $1
        else
            TERM=$bestterm ${sshcmd[@]} -p $port $1 
        fi
    fi
}
# complete hostnames in ~/.ssh/config
compdef 'compadd -- $(sed -n "/^Host \+[0-9a-zA-Z]/{s/Host \+\(.*\)/\1/p}" ~/.ssh/config)' remotesession

# Connect to first host:port in list that's available
function tryhosts()
{
    local host port
    for i in "$@"; do
        host=${i[(ws/:/)1]}        
        if [[ $i == *:* ]]; then port=${i[(ws/:/)2]}; else port=22; fi
        if nc -v -w 1 -z $host $port; then
            remotesession $host $port
            break
        fi
    done
}
