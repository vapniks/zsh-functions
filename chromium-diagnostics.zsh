# zsh functions for use with chromium browser when running with --remote-debugging-port option

# This function creates assoc arrays whose keys are tab ID's; $chromiumtitles has tab titles as values,
# and $chromiumurls has tab URLs as values.
# You can use reverse subscripting to find ID's of tabs with matching titles/URLs like this:
# ${chromiumurls[(R)*www.youtube.com*]} = ID's of all tabs visiting www.youtube.com
# ${chromiumtitles[(R)*zsh*]} = ID's of all tabs with titles containing "zsh"
load-chromium-arrays() {
    emulate -L zsh
    if ! command -v curl >/dev/null; then
	print -u2 "required command curl not found!"
	return 1
    fi
    if ! command -v jq >/dev/null; then
	print -u2 "required command jq not found!"
	return 1
    elif ! is-at-least 1.7 $(jq --version); then
	print -u2 "jq version needs to be > 1.7"
	return 1
    fi
    local json out t u w
    local -A opts
    local USAGE="Usage: load-chromium-arrays [-p PORT]
Create assoc arrays named chromiumtitles & chromiumurls whose keys are chromium tab ID's,
and whose values are tab titles & URLs respectively.
PORT is the remote debugging port used by chromium (default \${CDP_PORT:-9222})"
    zparseopts -D -A opts p: || { print -- $USAGE; return 1 }
    local port=${opts[-p]:-${CDP_PORT:-9222}}
    if [[ "$@" == *-h* ]]; then
	print -- $USAGE
	return 0
    fi
    typeset -gA chromiumtitles chromiumurls
    chromiumtitles=() chromiumurls=() 
    json=$(curl -sf http://localhost:${port}/json/list)  || {
        print -u2 "load-chromium-arrays: curl failed (is chromium-browser on :${port}?)"
        return 1
    }
    out=$(jq --raw-output0 '.[]|.title,.url,.id'<<<$json)\
	|| { print -u2 "load-chromium-arrays: jq failed"; return 1 }
    [[ -n $out ]] || return 0
    out=${out%$'\0'}
    for t u w in "${(@0)out}"; do
        chromiumtitles[${w}]=${t}
        chromiumurls[${w}]=${u}
    done
    print -- "load-chromium-arrays: created chromiumtitles & chromiumurls arrays"
}

# Function for printing tabs stored in $chromiumurls & $chromiumtitles
print-chromium-tabs() {
    if [[ $@ == *-h* ]]; then
	print -- "Usage: print-chromium-tabs [ID]...
Prints URL's and corresponding tab titles in \$chromiumurls & \$chromiumtitles arrays.
ID's are keys of \$chromiumurls & \$chromiumtitles. If none are given then print all tabs containing webpages."
	return 1
    fi
    local -a ids=("${@}")
    if (($#==0)); then
	local -a tids uids
	tids=( "${(@k)chromiumtitles}" ) uids=( "${(@k)chromiumurls[(R)http*]}" )
	ids=("${(@o)tids:*uids}")
    fi
    for id in "${ids[@]}"; do
	if [[ -n "${chromiumurls[$id]}" ]]; then
	    print -r -- "${chromiumurls[$id]}"$'\t'"\"${chromiumtitles[$id]}\""
	fi
    done
}

# Function for closing chromium tabs.
close-chromium-tabs() {
    local -A opts
    local USAGE="Usage: close-chromium-tabs [-p PORT] [ID]...
where PORT is the remote debugging port used by chromium (default \${CDP_PORT:-9222})
and ID's are tab ID's obtained from .id fields of chromium debug output at http://localhost:PORT/json/list"
    zparseopts -D -A opts p: || { print -- $USAGE; return 1 }
    local port=${opts[-p]:-${CDP_PORT:-9222}}
    if [[ "$@" == *-h* ]]; then
	print -- $USAGE
	return 0
    fi
    emulate -L zsh
    setopt extendedglob
    local id
    load-chromium-arrays >/dev/null || return 1
    if [[ ${#} -lt 1 ]]; then
	load-chromium-arrays
	return $?
    else
	load-chromium-arrays >/dev/null || return 1
    fi
    for id in ${@}; do
	if [[ $id == [A-Z0-9](#c32) ]]; then
	    if read -q "?Close tab with URL ${chromiumurls[${id}]}? [y/n] "; then
		curl -s http://localhost:${port}/json/close/$id
	    fi
	    print - ""
	else
	    print -u2 -- "Invalid tab ID: ${id}"
	    return 1
	fi
    done
}

# Function to print diagnostic information about chromium tabs.
chromium-tabs-diag() {
    local port iv id raw
    local -A opts
    if ! command -v curl >/dev/null; then
	print -u2 "required command curl not found!"
	return 1
    fi
    if ! command -v jq >/dev/null; then
	print -u2 "required command jq not found!"
	return 1
    fi
    if ! command -v websocat >/dev/null; then
	print -u2 "required command websocat not found!"
	return 1
    fi
    local USAGE="Usage: chromium-tabs-diag [-i INTERVAL] [-p PORT] [ID]...
Show simple diagnostics about chromium browser tabs.
Arguments:
 INVERVAL is seconds to wait between polling chromium for run time for calculating CPU & JS fields (default 1)
 PORT is the remote debugging port used by chromium (default \${CDP_PORT:-9222})
 ID's are the IDs of tabs to diagnose (they can be obtained from http://localhost:PORT/json/list)
Output fields:
 ID: the ID of the tab
 CPU: approx CPU usage as % of main thread activity
 JS: approx CPU usage evaluating javascript as % of main thread activity
 HEAP: javascript heap usage in MiB
 BUF: backing storage usage in MiB for ArrayBuffer storage, external strings, etc
 NODES: DOM node count
 VIS: visibility state (visible or hidden)
 TITLE: tab title"
    zparseopts -D -A opts p: i: || { print -- $USAGE; return 1 }
    iv=${opts[-i]:-1}
    port=${opts[-p]:-${CDP_PORT:-9222}}
    if [[ "$@" == *-h* ]]; then
	print -- $USAGE
	return 0
    fi
    if ! curl -fsS --max-time 2 "http://localhost:$port/json/version" >/dev/null; then
	return 1
    fi
    local -a ids=( "$@" )
    (( $#ids )) || ids=( ${(f)"$(curl -sf localhost:$port/json/list |
       jq -r '.[]|select(.type=="page")|.id')"} )
    (( $#ids )) || { print -u2 "diag: no targets"; return 1 }
    { print -r -- $'ID\tCPU\tJS\tHEAP\tBUF\tNODES\tVIS\tTITLE';
      for id in $ids; do
	  if [[ ! "$id" == [A-Z0-9](#c32) ]]; then
	      print -u2 -- "Invalid tab ID: ${id}"
	      return 1
	  fi
	  raw=$( { print -r -- '{"id":1,"method":"Performance.enable"}'
		   print -r -- '{"id":3,"method":"Performance.getMetrics"}'
                   print -r -- '{"id":4,"method":"Runtime.getHeapUsage"}'
                   print -r -- '{"id":2,"method":"Runtime.evaluate","params":{"expression":"[document.title,document.visibilityState,document.getElementsByTagName(\"*\").length].join(\"|\")","returnByValue":true}}'
                   sleep $iv
                   print -r -- '{"id":5,"method":"Performance.getMetrics"}'
		   sleep 0.3
		 } | timeout $((iv+8)) websocat -t ws://localhost:$port/devtools/page/$id 2>/dev/null )
	  [[ $raw == *'"id":5'* ]] || { print -r -- "$id[1,10]	DEAD/HUNG"; continue }
	  jq -sr --arg id ${id} --argjson cols $((COLUMNS-$#id-45)) --argjson iv $iv '
         INDEX(.[]|select(.id);.id|tostring) as $r
         | INDEX(($r["3"].result.metrics // [])[];.name) as $a
         | INDEX(($r["5"].result.metrics // [])[];.name) as $b
         | (($r["2"].result.result.value // "-|-")/"|") as $p
         | [ $id,
             (((($b.TaskDuration.value // 0)-($a.TaskDuration.value // 0))*100/$iv|floor|tostring)+"%"),
             (((($b.ScriptDuration.value // 0)-($a.ScriptDuration.value // 0))*100/$iv|floor|tostring)+"%"),
             (((($r["4"].result.usedSize // 0)/1048576|floor|tostring)+"M")),
             (((($r["4"].result.backingStorageSize // 0)/1048576|floor|tostring)+"M")),
             (($a.Nodes.value // 0)|tostring),
             ($p[1] // "-"),
             (($p[0] // "-")[0:$cols]) ] | @tsv' <<< $raw
      done } | column -t -s $'\t'
}
