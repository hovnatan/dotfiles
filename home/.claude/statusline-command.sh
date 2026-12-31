#!/bin/sh
# Claude Code statusLine: model + effort (blended with PS1-derived cwd/git branch)
#
# Hue budget -- one meaning per color, so nothing on the line reads two ways.
#
#   blue           path                    the PS1 in ~/.zshrc.shared's hue
#   blue           cache "cold"            the entry is gone; the next request
#                                          pays a full write
#   green          branch                  matches that PS1; "*" marks dirty,
#                                          "?" a dirty check that timed out
#   yellow         compaction 60-85%       warm, but not now (Ctx)
#                  cache <=10m
#   red            compaction >=85%        act now -- nothing else, ever
#                  cache <=2m              (Ctx)
#   cyan           model
#   bold magenta   @agent
#   weight only    effort ramp             plain / plain / 1m / 1;4m / 1;7m
#   plain          compaction under 60%
#                  cache >10m, "Cch--"
#                  "Ctx--"
#
#   ~/.dotfiles (main*)   Op5.5 hi   Ctx5%   Cch59m

# @sh quotes every value, so the eval is safe against anything the payload can
# carry (quotes, backslashes, `$(...)` in a session name). Not `echo "$input"
# | jq`, which under dash rewrites JSON escapes before jq ever sees them (\t
# and \n become raw control characters jq rejects, \\ collapses). A missing
# key becomes "", a value of the wrong shape becomes "" or "na" rather than an
# error, since any jq error here would blank the whole line. The current time
# comes from the same pass (`now`), which keeps the transcript fallback off
# GNU-only `date -d`.
# shellcheck disable=SC2154  # the variables below are assigned by this eval
eval "$(jq -r '
  def s(f): (f // "" | tostring);
  @sh "model_id=\(s(.model.id))",
  @sh "model_name=\(s(.model.display_name))",
  @sh "effort=\(s(.effort.level))",
  @sh "cwd=\(s(.workspace.current_dir))",
  @sh "ctx_used=\(s(.context_window.used_percentage))",
  @sh "ctx_of_limit=\(.context_window
                      | if (.total_input_tokens | numbers) and (.context_window_size | numbers) > 0
                        then (.total_input_tokens * 100 / .context_window_size | round | tostring)
                        else "" end)",
  @sh "agent_name=\(s(.agent.name))",
  @sh "transcript=\(s(.transcript_path))",
  @sh "now=\(now | floor)",
  @sh "cache_expires=\(if .prompt_cache == null then ""
                       else ((.prompt_cache.expires_at | numbers | floor | tostring) // "na") end)",
  @sh "cache_mark=\(if ((.prompt_cache // {}) | has("recache_tokens_if_cold") and .recache_tokens_if_cold == null)
                    then "~" else "" end)"
' 2>/dev/null)"

# Anything that reaches $(( )) must be an integer: dash treats a non-integer
# operand as a fatal error, not a wrong number, and a fatal error here draws
# an empty line instead of a degraded one.
case $now in '' | *[!0-9]*) cache_expires=na ;; esac
case $cache_expires in '' | na) ;; *[!0-9]*) cache_expires=na ;; esac

# "Opus 5 (1M context)" -> "Op5[1m]", "Haiku 4.5" -> "Ha4.5". The marker is
# rebuilt from the id, not the display name: Sonnet 5 and Fable 5.1 carry [1m]
# in the id while their display names say nothing about it.
model=$(printf '%s\n' "$model_name" \
  | sed -E -e 's/ \(1M context\)$//' -e 's/^(..)[^ ]* ([0-9].*)$/\1\2/')
case "$model_id" in
  *"[1m]"*) model="${model}[1m]" ;;
esac

# ultracode reports xhigh. An unknown level keeps its full name -- a new level
# should look unfamiliar rather than be silently truncated into one of the
# five below.
eff=""
if [ -n "$effort" ]; then
  case "$effort" in
    low)
      ecolor=''
      elabel='lo'
      ;;
    medium)
      ecolor=''
      elabel='md'
      ;;
    high)
      ecolor='\033[1m'
      elabel='hi'
      ;;
    xhigh)
      ecolor='\033[1;4m'
      elabel='xh'
      ;;
    max)
      ecolor='\033[1;7m'
      elabel='mx'
      ;;
    *)
      ecolor=''
      elabel="$effort"
      ;;
  esac
  eff=" ${ecolor}${elabel}\033[0m"
fi

# Matches PS1's path_abbrev and fish's prompt_pwd --dir-length 2:
# ~/.dotfiles/home/.config/fish -> ~/.do/ho/.co/fish.
case "$cwd" in
  "$HOME"*) full_path="~${cwd#"$HOME"}" ;;
  *) full_path="$cwd" ;;
esac

old_ifs=$IFS
IFS='/'
set -f
# shellcheck disable=SC2086  # split on IFS=/ on purpose; set -f above stops globbing
set -- $full_path
set +f
IFS=$old_ifs

if [ "$#" -le 1 ]; then
  path="$full_path"
else
  first="$1"
  shift
  if [ "$first" = "~" ]; then
    # shellcheck disable=SC2088  # display text, not a path to expand
    path="~/"
  else
    path="/"
  fi
  while [ "$#" -gt 1 ]; do
    part="$1"
    if [ -n "$part" ]; then
      case $part in
        .??*) part=${part%"${part#???}"} ;;
        ??*) part=${part%"${part#??}"} ;;
      esac
      path="${path}${part}/"
    else
      path="${path}/"
    fi
    shift
  done
  path="${path}${1}"
fi

# The same shape as git_prompt in ~/.zshrc.shared.
#
# The dirty check is bounded to one second. --no-optional-locks keeps this
# script from ever writing the index, which also means git cannot persist the
# stat data it refreshes: after a pull, a branch flip or an mtime sweep every
# run re-stats the whole tree (8-10s per run on a 40k-file checkout, measured)
# until some other command writes the index. `timeout` is coreutils; where it
# is missing the call runs unbounded.
bounded=""
if command -v timeout >/dev/null 2>&1; then
  bounded="timeout 1"
elif command -v gtimeout >/dev/null 2>&1; then
  bounded="gtimeout 1"
fi
branch=""
if git -C "$cwd" --no-optional-locks rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  ref=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null)
  [ -z "$ref" ] && ref=$(git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
  if [ -n "$ref" ]; then
    dirty=""
    status=$($bounded git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null)
    if [ $? -eq 124 ]; then
      dirty="?"
    elif [ -n "$status" ]; then
      dirty="*"
    fi
    branch=" \033[32m(${ref}${dirty})\033[0m"
  fi
fi

# Absent unless the session is running as a custom agent type via --agent / a
# .claude/agents/*.md slug.
agent=""
if [ -n "$agent_name" ]; then
  agent=" \033[1;35m@${agent_name}\033[0m"
fi

gauge_color() {
  if [ "$1" -ge 85 ]; then
    printf '\033[31m'
  elif [ "$1" -ge 60 ]; then
    printf '\033[33m'
  else
    printf ''
  fi
}

# The payload carries no percentage until the session's first API response (it
# is measured from that response's usage; /context's number is a local
# estimate that never reaches the payload). The number is the share of the
# model's own limit (context_window_size, 1M for Opus 5.5); the hue follows
# used_percentage, which Claude Code measures against the smaller auto-compact
# window, i.e. how near compaction is.
if [ -n "$ctx_used" ] && [ -n "$ctx_of_limit" ]; then
  ctx="   $(gauge_color "$(printf '%.0f' "$ctx_used")")Ctx${ctx_of_limit}%\033[0m"
else
  ctx="   Ctx--"
fi

# Prompt-cache countdown. Two sources, in order of authority:
#
#   payload.prompt_cache   measured. expires_at is the last request's dispatch
#                          (or the last cache touch, which never surfaces as a
#                          message) plus the TTL the server actually applied,
#                          and it is exact. null when the last response carried
#                          no cache tokens at all (caching disabled, a gateway
#                          that reports none): that is "na", not "cold" --
#                          nothing expired. The tracker behind it is PER
#                          PROCESS and starts empty, so the key is absent until
#                          this process completes its first request.
#
#   the transcript         inferred, to fill that gap. The last main-thread
#                          reply, dated from the user/tool_result line that
#                          dispatched it -- the cache lifetime runs from request
#                          START and generation time counts against it, while a
#                          reply's own timestamp is written as its blocks
#                          finish -- plus
#                          the TTL that reply's usage recorded (ephemeral_1h vs
#                          ephemeral_5m: this account drops to 5m under
#                          overage), carried forward across pure-hit replies the
#                          way the tracker does. Synthetic replies ("No response
#                          requested." at resume, API errors) are skipped: they
#                          never touched the cache. Sidechain (subagent) replies
#                          are skipped: they cache a different prefix.
#
#   neither                "na". A brand-new session, a transcript with no
#                          reply in it, or one this process cannot read.
#
# A leading "~" means unconfirmed: the number is real but the next request may
# not hit the entry it describes. Every inferred value carries it, "cold"
# included -- the transcript is only a lower bound on the last touch, since
# Claude Code's own side requests (title, memory, summaries) can refresh the
# entry without writing a main-thread line. A measured value carries it when a
# drop is pending (recache_tokens_if_cold is null: /compact, rewind, a
# microcompact): the entry is warm, but the next request rewrites from the
# first replaced position.
#
# The whole-file pass behind the 2MB tail exists for a single multi-megabyte
# line (an image tool result) splitting the tail.
#
# Colour bands follow the LABEL (red through "2m", yellow through "10m") so
# one number never wears two colours.
if [ -z "$cache_expires" ]; then
  if [ -r "$transcript" ]; then
    # shellcheck disable=SC2016  # a jq program: $m is jq's variable, not the shell's
    infer='
      reduce (inputs | fromjson? // empty | select(.isSidechain == false)) as $m
        ({prev: null, anchor: null, ttl: 3600};
         if $m.type == "user" then .prev = $m.timestamp
         elif $m.type == "assistant" and $m.message.model != "<synthetic>" then
           .anchor = (.prev // $m.timestamp)
           | ($m.message.usage.cache_creation // {}) as $cc
           | if ($cc.ephemeral_1h_input_tokens // 0) > 0 then .ttl = 3600
             elif ($cc.ephemeral_5m_input_tokens // 0) > 0 then .ttl = 300
             else . end
         else . end)
      | select(.anchor != null)
      | (.anchor | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601) + .ttl | floor'
    tail_bytes=2000000
    cache_expires=$(tail -c "$tail_bytes" "$transcript" 2>/dev/null | jq -rRn "$infer" 2>/dev/null)
    if [ -z "$cache_expires" ] && [ $(($(wc -c <"$transcript"))) -gt "$tail_bytes" ]; then
      cache_expires=$(jq -rRn "$infer" "$transcript" 2>/dev/null)
    fi
  fi
  case $cache_expires in
    '' | *[!0-9]*) cache_expires=na ;;
    *) cache_mark="~" ;;
  esac
fi

if [ "$cache_expires" = na ]; then
  cache_txt="Cch--"
  cache_mark=""
  pcolor=''
else
  cache_left=$((cache_expires - now))
  if [ "$cache_left" -le 0 ]; then
    cache_txt="${cache_mark}cold"
    pcolor='\033[34m'
  else
    if [ "$cache_left" -ge 60 ]; then
      cache_txt="Cch${cache_mark}$((cache_left / 60))m"
    else
      cache_txt="Cch${cache_mark}${cache_left}s"
    fi
    if [ "$cache_left" -lt 180 ]; then
      pcolor='\033[31m'
    elif [ "$cache_left" -lt 660 ]; then
      pcolor='\033[33m'
    else
      pcolor=''
    fi
  fi
fi
cache="   ${pcolor}${cache_txt}\033[0m"

printf '\033[34m%s\033[0m%b%b   \033[36m%s\033[0m%b%b%b' "$path" "$branch" "$agent" "$model" "$eff" "$ctx" "$cache"
