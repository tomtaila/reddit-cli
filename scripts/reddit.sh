#!/usr/bin/env bash
# reddit.sh — A pure Bash Reddit CLI (no Node.js required)
# Dependencies: curl, jq, and optionally $EDITOR for composing text

set -euo pipefail

VERSION="0.1.0"
CONFIG_DIR="${HOME}/.config/reddit-cli"
CONFIG_FILE="${CONFIG_DIR}/config.json"
BASE_URL="https://oauth.reddit.com"
TOKEN_URL="https://www.reddit.com/api/v1/access_token"
REVOKE_URL="https://www.reddit.com/api/v1/revoke_token"

# ─── Colors ──────────────────────────────────────────────────────────────────

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

# ─── Utility Functions ──────────────────────────────────────────────────────

die() { echo -e "${RED}Error: $*${RESET}" >&2; exit 1; }

check_deps() {
  command -v curl >/dev/null 2>&1 || die "curl is required but not installed"
  command -v jq >/dev/null 2>&1 || die "jq is required but not installed"
}

ensure_config_dir() {
  [[ -d "$CONFIG_DIR" ]] || mkdir -p "$CONFIG_DIR"
}

# ─── Config Functions ───────────────────────────────────────────────────────

config_get() {
  local key="$1"
  # Check environment variables first (REDDIT_CLIENT_ID, REDDIT_CLIENT_SECRET, etc.)
  case "$key" in
    clientId)     [[ -n "${REDDIT_CLIENT_ID:-}" ]]     && { echo "$REDDIT_CLIENT_ID"; return; } ;;
    clientSecret) [[ -n "${REDDIT_CLIENT_SECRET:-}" ]] && { echo "$REDDIT_CLIENT_SECRET"; return; } ;;
    username)     [[ -n "${REDDIT_USERNAME:-}" ]]       && { echo "$REDDIT_USERNAME"; return; } ;;
    password)     [[ -n "${REDDIT_PASSWORD:-}" ]]       && { echo "$REDDIT_PASSWORD"; return; } ;;
    accessToken)  [[ -n "${REDDIT_ACCESS_TOKEN:-}" ]]   && { echo "$REDDIT_ACCESS_TOKEN"; return; } ;;
  esac
  [[ -f "$CONFIG_FILE" ]] && jq -r ".$key // empty" "$CONFIG_FILE" 2>/dev/null
}

config_set() {
  ensure_config_dir
  local tmp
  if [[ -f "$CONFIG_FILE" ]]; then
    tmp=$(jq "$1" "$CONFIG_FILE")
  else
    tmp=$(echo '{}' | jq "$1")
  fi
  echo "$tmp" > "$CONFIG_FILE"
  chmod 600 "$CONFIG_FILE"
}

# ─── Auth Functions ─────────────────────────────────────────────────────────

get_access_token() {
  local token expires_at now
  token=$(config_get accessToken)
  expires_at=$(config_get expiresAt)
  now=$(date +%s)

  if [[ -z "$token" ]]; then
    die "Not logged in. Run: reddit.sh auth login"
  fi

  # Refresh if expired (with 60s buffer)
  if [[ -n "$expires_at" ]] && (( now >= expires_at - 60 )); then
    refresh_token
    token=$(config_get accessToken)
  fi

  echo "$token"
}

refresh_token() {
  local client_id client_secret username password
  client_id=$(config_get clientId)
  client_secret=$(config_get clientSecret)
  username=$(config_get username)
  password=$(config_get password)

  if [[ -z "$client_id" || -z "$client_secret" || -z "$username" || -z "$password" ]]; then
    die "Missing credentials. Run: reddit.sh auth login"
  fi

  local response
  response=$(curl -s -X POST "$TOKEN_URL" \
    -u "${client_id}:${client_secret}" \
    -A "reddit-cli-bash:v${VERSION} (by /u/${username})" \
    -d "grant_type=password&username=${username}&password=${password}")

  local access_token error
  access_token=$(echo "$response" | jq -r '.access_token // empty')
  error=$(echo "$response" | jq -r '.error // empty')

  if [[ -n "$error" || -z "$access_token" ]]; then
    die "Token refresh failed: ${error:-unknown error}"
  fi

  local expires_in expires_at
  expires_in=$(echo "$response" | jq -r '.expires_in // 3600')
  expires_at=$(( $(date +%s) + expires_in ))

  config_set ".accessToken = \"$access_token\" | .expiresAt = $expires_at"
}

user_agent() {
  local username
  username=$(config_get username)
  echo "reddit-cli-bash:v${VERSION} (by /u/${username:-unknown})"
}

# ─── API Client ─────────────────────────────────────────────────────────────

api_get() {
  local endpoint="$1"; shift
  local token
  token=$(get_access_token)
  curl -s -H "Authorization: bearer $token" \
    -H "User-Agent: $(user_agent)" \
    "$BASE_URL/$endpoint" "$@"
}

api_post() {
  local endpoint="$1"; shift
  local token
  token=$(get_access_token)
  curl -s -X POST \
    -H "Authorization: bearer $token" \
    -H "User-Agent: $(user_agent)" \
    "$BASE_URL/$endpoint" "$@"
}

# Build query string from key=value pairs
build_qs() {
  local qs=""
  for param in "$@"; do
    local key="${param%%=*}"
    local val="${param#*=}"
    if [[ -n "$val" ]]; then
      [[ -n "$qs" ]] && qs+="&"
      qs+="${key}=$(urlencode "$val")"
    fi
  done
  echo "$qs"
}

urlencode() {
  local string="$1"
  python3 -c "import urllib.parse; print(urllib.parse.quote('$string', safe=''))" 2>/dev/null || echo "$string"
}

# ─── Formatting Functions ───────────────────────────────────────────────────

format_score() {
  local score=$1
  if (( score > 1000 )); then
    echo -e "${BOLD}${YELLOW}${score}${RESET}"
  elif (( score > 0 )); then
    echo -e "${GREEN}${score}${RESET}"
  elif (( score < 0 )); then
    echo -e "${RED}${score}${RESET}"
  else
    echo -e "${DIM}${score}${RESET}"
  fi
}

time_ago() {
  local timestamp=$1
  local now
  now=$(date +%s)
  local diff=$(( now - timestamp ))

  if (( diff < 60 )); then echo "${diff}s ago"
  elif (( diff < 3600 )); then echo "$(( diff / 60 ))m ago"
  elif (( diff < 86400 )); then echo "$(( diff / 3600 ))h ago"
  elif (( diff < 2592000 )); then echo "$(( diff / 86400 ))d ago"
  elif (( diff < 31536000 )); then echo "$(( diff / 2592000 ))mo ago"
  else echo "$(( diff / 31536000 ))y ago"
  fi
}

format_number() {
  local n=$1
  if (( n >= 1000000 )); then
    printf "%.1fM" "$(echo "$n / 1000000" | bc -l)"
  elif (( n >= 1000 )); then
    printf "%.1fk" "$(echo "$n / 1000" | bc -l)"
  else
    echo "$n"
  fi
}

print_post() {
  local json="$1"
  local index="${2:-}"

  local title subreddit author score num_comments created id permalink
  local is_pinned is_locked over_18 spoiler selftext url is_self

  title=$(echo "$json" | jq -r '.title')
  subreddit=$(echo "$json" | jq -r '.subreddit_name_prefixed')
  author=$(echo "$json" | jq -r '.author')
  score=$(echo "$json" | jq -r '.score')
  num_comments=$(echo "$json" | jq -r '.num_comments')
  created=$(echo "$json" | jq -r '.created_utc | floor')
  id=$(echo "$json" | jq -r '.id')
  permalink=$(echo "$json" | jq -r '.permalink')
  is_pinned=$(echo "$json" | jq -r '.stickied')
  is_locked=$(echo "$json" | jq -r '.locked')
  over_18=$(echo "$json" | jq -r '.over_18')
  spoiler=$(echo "$json" | jq -r '.spoiler')
  is_self=$(echo "$json" | jq -r '.is_self')
  url=$(echo "$json" | jq -r '.url')

  local badges=""
  [[ "$is_pinned" == "true" ]] && badges+="${MAGENTA}[pinned]${RESET} "
  [[ "$is_locked" == "true" ]] && badges+="${RED}[locked]${RESET} "
  [[ "$over_18" == "true" ]] && badges+="${RED}[NSFW]${RESET} "
  [[ "$spoiler" == "true" ]] && badges+="${YELLOW}[spoiler]${RESET} "

  local prefix=""
  [[ -n "$index" ]] && prefix="${DIM}${index}.${RESET} "

  echo -e "${prefix}$(format_score "$score") ${BOLD}${title}${RESET} ${badges}"
  echo -e "   ${CYAN}${subreddit}${RESET} · ${BLUE}u/${author}${RESET} · ${DIM}$(time_ago "$created")${RESET} · ${DIM}💬 ${num_comments}${RESET}"
  [[ "$is_self" == "false" ]] && echo -e "   ${DIM}🔗 ${url}${RESET}"
  echo -e "   ${DIM}ID: ${id}${RESET}"
  echo ""
}

print_comment() {
  local json="$1"
  local depth="${2:-0}"
  local op_author="${3:-}"

  local author body score created id is_op is_mod
  author=$(echo "$json" | jq -r '.author // "[deleted]"')
  body=$(echo "$json" | jq -r '.body // ""')
  score=$(echo "$json" | jq -r '.score // 0')
  created=$(echo "$json" | jq -r '.created_utc // 0 | floor')
  id=$(echo "$json" | jq -r '.id // ""')
  is_mod=$(echo "$json" | jq -r '.distinguished // ""')

  # Build indent
  local indent=""
  local colors=("$BLUE" "$GREEN" "$YELLOW" "$MAGENTA" "$CYAN")
  for (( i=0; i<depth; i++ )); do
    local color_idx=$(( i % ${#colors[@]} ))
    indent+="${colors[$color_idx]}│${RESET} "
  done

  # Author badges
  local author_badges=""
  [[ "$author" == "$op_author" && -n "$op_author" ]] && author_badges+=" ${CYAN}[OP]${RESET}"
  [[ "$is_mod" == "moderator" ]] && author_badges+=" ${GREEN}[M]${RESET}"
  [[ "$is_mod" == "admin" ]] && author_badges+=" ${RED}[A]${RESET}"

  echo -e "${indent}${BLUE}u/${author}${RESET}${author_badges} · $(format_score "$score") · ${DIM}$(time_ago "$created")${RESET} ${DIM}(${id})${RESET}"

  # Print body with indent
  while IFS= read -r line; do
    echo -e "${indent}  ${line}"
  done <<< "$body"
  echo -e "${indent}"
}

print_comments_tree() {
  local json="$1"
  local depth="${2:-0}"
  local max_depth="${3:-5}"
  local op_author="${4:-}"

  if (( depth >= max_depth )); then
    return
  fi

  local count
  count=$(echo "$json" | jq 'length')

  for (( i=0; i<count; i++ )); do
    local kind
    kind=$(echo "$json" | jq -r ".[$i].kind")

    if [[ "$kind" == "t1" ]]; then
      local data
      data=$(echo "$json" | jq ".[$i].data")
      print_comment "$data" "$depth" "$op_author"

      # Recurse into replies
      local replies_kind
      replies_kind=$(echo "$data" | jq -r '.replies | type')
      if [[ "$replies_kind" == "object" ]]; then
        local reply_children
        reply_children=$(echo "$data" | jq '.replies.data.children')
        print_comments_tree "$reply_children" $(( depth + 1 )) "$max_depth" "$op_author"
      fi
    elif [[ "$kind" == "more" ]]; then
      local more_count
      more_count=$(echo "$json" | jq -r ".[$i].data.count")
      if (( more_count > 0 )); then
        local indent=""
        for (( j=0; j<depth; j++ )); do
          indent+="  "
        done
        echo -e "${indent}${DIM}[${more_count} more replies]${RESET}"
      fi
    fi
  done
}

# ─── Read user input (with optional prompt) ─────────────────────────────────

prompt_input() {
  local prompt="$1"
  local var
  read -rp "$(echo -e "${BOLD}${prompt}:${RESET} ")" var
  echo "$var"
}

prompt_password() {
  local prompt="$1"
  local var
  read -rsp "$(echo -e "${BOLD}${prompt}:${RESET} ")" var
  echo ""
  echo "$var"
}

prompt_editor() {
  local tmpfile
  tmpfile=$(mktemp /tmp/reddit-cli-XXXXXX.md)
  ${EDITOR:-vi} "$tmpfile"
  cat "$tmpfile"
  rm -f "$tmpfile"
}

prompt_select() {
  local prompt="$1"; shift
  local options=("$@")
  echo -e "${BOLD}${prompt}:${RESET}" >&2
  for i in "${!options[@]}"; do
    echo "  $((i+1)). ${options[$i]}" >&2
  done
  local choice
  read -rp "Choice [1-${#options[@]}]: " choice
  echo "${options[$((choice-1))]}"
}

# ─── Normalize IDs ──────────────────────────────────────────────────────────

ensure_fullname() {
  local id="$1"
  local prefix="$2"  # t1_, t3_, etc.
  if [[ "$id" == ${prefix}* ]]; then
    echo "$id"
  else
    echo "${prefix}${id}"
  fi
}

strip_prefix() {
  local id="$1"
  echo "${id#t?_}"
}

# ═══════════════════════════════════════════════════════════════════════════
# COMMANDS
# ═══════════════════════════════════════════════════════════════════════════

# ─── auth ────────────────────────────────────────────────────────────────────

cmd_auth_login() {
  echo -e "${BOLD}Reddit CLI Login${RESET}"
  echo -e "${DIM}Create a Reddit app at https://www.reddit.com/prefs/apps/ (type: script)${RESET}"
  echo ""

  local client_id client_secret username password
  client_id=$(prompt_input "Client ID")
  client_secret=$(prompt_input "Client Secret")
  username=$(prompt_input "Reddit Username")
  password=$(prompt_password "Reddit Password")

  echo -e "\n${DIM}Authenticating...${RESET}"

  local response
  response=$(curl -s -X POST "$TOKEN_URL" \
    -u "${client_id}:${client_secret}" \
    -A "reddit-cli-bash:v${VERSION} (by /u/${username})" \
    -d "grant_type=password&username=$(urlencode "$username")&password=$(urlencode "$password")")

  local access_token error
  access_token=$(echo "$response" | jq -r '.access_token // empty')
  error=$(echo "$response" | jq -r '.error // empty')

  if [[ -n "$error" || -z "$access_token" ]]; then
    die "Login failed: ${error:-unknown error}. Check your credentials."
  fi

  local expires_in expires_at
  expires_in=$(echo "$response" | jq -r '.expires_in // 3600')
  expires_at=$(( $(date +%s) + expires_in ))

  ensure_config_dir
  jq -n \
    --arg cid "$client_id" \
    --arg cs "$client_secret" \
    --arg u "$username" \
    --arg p "$password" \
    --arg at "$access_token" \
    --argjson ea "$expires_at" \
    '{clientId: $cid, clientSecret: $cs, username: $u, password: $p, accessToken: $at, expiresAt: $ea}' \
    > "$CONFIG_FILE"
  chmod 600 "$CONFIG_FILE"

  echo -e "${GREEN}✓ Logged in as u/${username}${RESET}"
}

cmd_auth_logout() {
  local token client_id client_secret username
  token=$(config_get accessToken)
  client_id=$(config_get clientId)
  client_secret=$(config_get clientSecret)
  username=$(config_get username)

  if [[ -n "$token" && -n "$client_id" && -n "$client_secret" ]]; then
    curl -s -X POST "$REVOKE_URL" \
      -u "${client_id}:${client_secret}" \
      -A "reddit-cli-bash:v${VERSION} (by /u/${username:-unknown})" \
      -d "token=${token}&token_type_hint=access_token" >/dev/null 2>&1 || true
  fi

  rm -f "$CONFIG_FILE"
  echo -e "${GREEN}✓ Logged out${RESET}"
}

cmd_auth_status() {
  local token username expires_at
  token=$(config_get accessToken)
  username=$(config_get username)
  expires_at=$(config_get expiresAt)

  if [[ -z "$token" ]]; then
    echo -e "${RED}Not logged in${RESET}"
    return 1
  fi

  echo -e "${BOLD}Auth Status${RESET}"
  echo -e "  User:    ${CYAN}u/${username}${RESET}"
  echo -e "  Config:  ${DIM}${CONFIG_FILE}${RESET}"

  local now
  now=$(date +%s)
  if [[ -n "$expires_at" ]]; then
    if (( now < expires_at )); then
      local remaining=$(( expires_at - now ))
      echo -e "  Token:   ${GREEN}valid${RESET} (expires in ${remaining}s)"
    else
      echo -e "  Token:   ${YELLOW}expired (will auto-refresh)${RESET}"
    fi
  fi

  # Verify with API
  local me
  me=$(api_get "api/v1/me" 2>/dev/null || echo "{}")
  local karma
  karma=$(echo "$me" | jq -r '.total_karma // "unknown"')
  echo -e "  Karma:   ${karma}"
}

# ─── browse ──────────────────────────────────────────────────────────────────

cmd_browse() {
  local subreddit="" sort="hot" time="" limit=25 after="" json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -s|--sort) sort="$2"; shift 2 ;;
      -t|--time) time="$2"; shift 2 ;;
      -l|--limit) limit="$2"; shift 2 ;;
      --after) after="$2"; shift 2 ;;
      --before) shift 2 ;;  # consumed but unused in display
      --json) json_mode=true; shift ;;
      -*)  die "Unknown option: $1" ;;
      *)
        subreddit="${1#r/}"
        shift ;;
    esac
  done

  local endpoint
  if [[ -n "$subreddit" ]]; then
    endpoint="r/${subreddit}/${sort}"
  else
    endpoint="${sort}"
  fi

  local qs="raw_json=1&limit=${limit}"
  [[ -n "$time" ]] && qs+="&t=${time}"
  [[ -n "$after" ]] && qs+="&after=${after}"

  local response
  response=$(api_get "${endpoint}?${qs}")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  local sub_display
  [[ -n "$subreddit" ]] && sub_display="r/${subreddit}" || sub_display="Frontpage"
  echo -e "${BOLD}${sub_display}${RESET} · ${sort}${time:+ · ${time}}"
  echo ""

  local count
  count=$(echo "$response" | jq '.data.children | length')

  for (( i=0; i<count; i++ )); do
    local post_data
    post_data=$(echo "$response" | jq ".data.children[$i].data")
    print_post "$post_data" "$(( i + 1 ))"
  done

  # Pagination
  local after_cursor before_cursor
  after_cursor=$(echo "$response" | jq -r '.data.after // empty')
  before_cursor=$(echo "$response" | jq -r '.data.before // empty')

  if [[ -n "$after_cursor" ]]; then
    echo -e "${DIM}Next page: reddit.sh browse ${subreddit} -s ${sort} --after ${after_cursor}${RESET}"
  fi
}

# ─── search ──────────────────────────────────────────────────────────────────

cmd_search() {
  local query="" subreddit="" sort="relevance" time="" limit=25 after="" type="" json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -r|--subreddit) subreddit="${2#r/}"; shift 2 ;;
      -s|--sort) sort="$2"; shift 2 ;;
      -t|--time) time="$2"; shift 2 ;;
      -l|--limit) limit="$2"; shift 2 ;;
      --after) after="$2"; shift 2 ;;
      --type) type="$2"; shift 2 ;;
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) query="$1"; shift ;;
    esac
  done

  [[ -z "$query" ]] && die "Usage: reddit.sh search <query> [options]"

  local endpoint
  if [[ -n "$subreddit" ]]; then
    endpoint="r/${subreddit}/search"
  else
    endpoint="search"
  fi

  local qs="raw_json=1&q=$(urlencode "$query")&sort=${sort}&limit=${limit}&restrict_sr=${subreddit:+true}"
  [[ -n "$time" ]] && qs+="&t=${time}"
  [[ -n "$after" ]] && qs+="&after=${after}"
  [[ -n "$type" ]] && qs+="&type=${type}"

  local response
  response=$(api_get "${endpoint}?${qs}")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  echo -e "${BOLD}Search: \"${query}\"${RESET}${subreddit:+ in r/${subreddit}}"
  echo ""

  local count
  count=$(echo "$response" | jq '.data.children | length')

  for (( i=0; i<count; i++ )); do
    local post_data
    post_data=$(echo "$response" | jq ".data.children[$i].data")
    print_post "$post_data" "$(( i + 1 ))"
  done

  local after_cursor
  after_cursor=$(echo "$response" | jq -r '.data.after // empty')
  [[ -n "$after_cursor" ]] && echo -e "${DIM}Next page: --after ${after_cursor}${RESET}"
}

# ─── post ────────────────────────────────────────────────────────────────────

cmd_post_show() {
  local id="" sort="confidence" depth=5 json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -s|--sort) sort="$2"; shift 2 ;;
      -d|--depth) depth="$2"; shift 2 ;;
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) id="$1"; shift ;;
    esac
  done

  [[ -z "$id" ]] && die "Usage: reddit.sh post show <id>"
  id=$(strip_prefix "$id")

  local response
  response=$(api_get "comments/${id}?raw_json=1&sort=${sort}&depth=${depth}")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  # Post details
  local post_data
  post_data=$(echo "$response" | jq '.[0].data.children[0].data')

  local title author subreddit score selftext url is_self created num_comments
  title=$(echo "$post_data" | jq -r '.title')
  author=$(echo "$post_data" | jq -r '.author')
  subreddit=$(echo "$post_data" | jq -r '.subreddit_name_prefixed')
  score=$(echo "$post_data" | jq -r '.score')
  selftext=$(echo "$post_data" | jq -r '.selftext // ""')
  url=$(echo "$post_data" | jq -r '.url')
  is_self=$(echo "$post_data" | jq -r '.is_self')
  created=$(echo "$post_data" | jq -r '.created_utc | floor')
  num_comments=$(echo "$post_data" | jq -r '.num_comments')

  echo -e "${BOLD}${title}${RESET}"
  echo -e "${CYAN}${subreddit}${RESET} · ${BLUE}u/${author}${RESET} · $(format_score "$score") · ${DIM}$(time_ago "$created")${RESET} · ${DIM}💬 ${num_comments}${RESET}"
  [[ "$is_self" == "false" ]] && echo -e "🔗 ${url}"
  echo ""

  if [[ -n "$selftext" && "$selftext" != "null" ]]; then
    echo "$selftext"
    echo ""
  fi

  # Comments
  echo -e "${BOLD}━━━ Comments ━━━${RESET}"
  echo ""

  local comments
  comments=$(echo "$response" | jq '.[1].data.children')
  print_comments_tree "$comments" 0 "$depth" "$author"
}

cmd_post_submit() {
  local subreddit="" title="" kind="" text="" url="" json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --subreddit) subreddit="${2#r/}"; shift 2 ;;
      --title) title="$2"; shift 2 ;;
      --kind) kind="$2"; shift 2 ;;
      --text) text="$2"; shift 2 ;;
      --url) url="$2"; shift 2 ;;
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) shift ;;
    esac
  done

  [[ -z "$subreddit" ]] && subreddit=$(prompt_input "Subreddit")
  [[ -z "$title" ]] && title=$(prompt_input "Title")
  [[ -z "$kind" ]] && kind=$(prompt_select "Post type" "self" "link")

  if [[ "$kind" == "self" ]]; then
    [[ -z "$text" ]] && text=$(prompt_editor)
  elif [[ "$kind" == "link" ]]; then
    [[ -z "$url" ]] && url=$(prompt_input "URL")
  fi

  local post_data="sr=${subreddit}&title=$(urlencode "$title")&kind=${kind}&resubmit=true&api_type=json"
  [[ "$kind" == "self" ]] && post_data+="&text=$(urlencode "$text")"
  [[ "$kind" == "link" ]] && post_data+="&url=$(urlencode "$url")"

  local response
  response=$(api_post "api/submit" -d "$post_data")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  local errors post_url
  errors=$(echo "$response" | jq -r '.json.errors | length')
  if (( errors > 0 )); then
    echo "$response" | jq -r '.json.errors[][1]'
    die "Failed to submit post"
  fi

  post_url=$(echo "$response" | jq -r '.json.data.url // empty')
  echo -e "${GREEN}✓ Post submitted!${RESET}"
  [[ -n "$post_url" ]] && echo -e "  ${post_url}"
}

cmd_post_edit() {
  local id="" text=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --text) text="$2"; shift 2 ;;
      -*) die "Unknown option: $1" ;;
      *) id="$1"; shift ;;
    esac
  done

  [[ -z "$id" ]] && die "Usage: reddit.sh post edit <id> [--text <text>]"
  id=$(ensure_fullname "$id" "t3_")

  [[ -z "$text" ]] && text=$(prompt_editor)

  local response
  response=$(api_post "api/editusertext" -d "thing_id=${id}&text=$(urlencode "$text")&api_type=json")

  echo -e "${GREEN}✓ Post updated${RESET}"
}

cmd_post_delete() {
  local id="$1"
  [[ -z "$id" ]] && die "Usage: reddit.sh post delete <id>"
  id=$(ensure_fullname "$id" "t3_")

  api_post "api/del" -d "id=${id}" >/dev/null
  echo -e "${GREEN}✓ Post deleted${RESET}"
}

# ─── comment / reply ────────────────────────────────────────────────────────

cmd_comment() {
  local id="" text=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --text) text="$2"; shift 2 ;;
      -*) die "Unknown option: $1" ;;
      *) id="$1"; shift ;;
    esac
  done

  [[ -z "$id" ]] && die "Usage: reddit.sh comment <post-id> [--text <text>]"
  id=$(ensure_fullname "$id" "t3_")

  [[ -z "$text" ]] && text=$(prompt_editor)

  local response
  response=$(api_post "api/comment" -d "thing_id=${id}&text=$(urlencode "$text")&api_type=json")

  local errors
  errors=$(echo "$response" | jq -r '.json.errors | length // 0')
  if [[ "$errors" != "0" ]] && (( errors > 0 )); then
    echo "$response" | jq -r '.json.errors[][1]' 2>/dev/null
    die "Failed to post comment"
  fi

  echo -e "${GREEN}✓ Comment posted${RESET}"
}

cmd_reply() {
  local id="" text=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --text) text="$2"; shift 2 ;;
      -*) die "Unknown option: $1" ;;
      *) id="$1"; shift ;;
    esac
  done

  [[ -z "$id" ]] && die "Usage: reddit.sh reply <comment-id> [--text <text>]"
  id=$(ensure_fullname "$id" "t1_")

  [[ -z "$text" ]] && text=$(prompt_editor)

  local response
  response=$(api_post "api/comment" -d "thing_id=${id}&text=$(urlencode "$text")&api_type=json")

  echo -e "${GREEN}✓ Reply posted${RESET}"
}

# ─── vote ────────────────────────────────────────────────────────────────────

cmd_vote() {
  local direction="$1"
  local id="$2"

  [[ -z "$id" ]] && die "Usage: reddit.sh vote <up|down|clear> <id>"

  # Auto-detect prefix: if no t?_ prefix, try t3_ (post) by default
  if [[ ! "$id" =~ ^t[0-9]_ ]]; then
    id="t3_${id}"
  fi

  local dir
  case "$direction" in
    up) dir=1 ;;
    down) dir=-1 ;;
    clear) dir=0 ;;
    *) die "Invalid vote direction: $direction (use up, down, or clear)" ;;
  esac

  api_post "api/vote" -d "id=${id}&dir=${dir}" >/dev/null
  echo -e "${GREEN}✓ Vote recorded (${direction})${RESET}"
}

# ─── subreddit ───────────────────────────────────────────────────────────────

cmd_sub_info() {
  local name="" json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) name="${1#r/}"; shift ;;
    esac
  done

  [[ -z "$name" ]] && die "Usage: reddit.sh sub info <name>"

  local response
  response=$(api_get "r/${name}/about?raw_json=1")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  local data
  data=$(echo "$response" | jq '.data')

  local display_name subscribers active desc created nsfw
  display_name=$(echo "$data" | jq -r '.display_name_prefixed')
  subscribers=$(echo "$data" | jq -r '.subscribers')
  active=$(echo "$data" | jq -r '.active_user_count // "?"')
  desc=$(echo "$data" | jq -r '.public_description // ""')
  created=$(echo "$data" | jq -r '.created_utc | floor')
  nsfw=$(echo "$data" | jq -r '.over18')

  echo -e "${BOLD}${display_name}${RESET}"
  [[ "$nsfw" == "true" ]] && echo -e "${RED}[NSFW]${RESET}"
  echo -e "  Subscribers: ${BOLD}$(format_number "$subscribers")${RESET}"
  echo -e "  Online:      ${GREEN}${active}${RESET}"
  echo -e "  Created:     ${DIM}$(time_ago "$created")${RESET}"
  echo ""
  [[ -n "$desc" && "$desc" != "null" ]] && echo -e "$desc"
}

cmd_sub_join() {
  local name="${1#r/}"
  [[ -z "$name" ]] && die "Usage: reddit.sh sub join <name>"
  api_post "api/subscribe" -d "action=sub&sr_name=${name}" >/dev/null
  echo -e "${GREEN}✓ Subscribed to r/${name}${RESET}"
}

cmd_sub_leave() {
  local name="${1#r/}"
  [[ -z "$name" ]] && die "Usage: reddit.sh sub leave <name>"
  api_post "api/subscribe" -d "action=unsub&sr_name=${name}" >/dev/null
  echo -e "${GREEN}✓ Unsubscribed from r/${name}${RESET}"
}

cmd_sub_list() {
  local limit=100 json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -l|--limit) limit="$2"; shift 2 ;;
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) shift ;;
    esac
  done

  local response
  response=$(api_get "subreddits/mine/subscriber?raw_json=1&limit=${limit}")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  echo -e "${BOLD}Your Subreddits${RESET}"
  echo ""

  echo "$response" | jq -r '.data.children[].data | "\(.display_name_prefixed)\t\(.subscribers)"' | \
  while IFS=$'\t' read -r name subs; do
    echo -e "  ${CYAN}${name}${RESET} ${DIM}($(format_number "$subs") subscribers)${RESET}"
  done
}

# ─── user ────────────────────────────────────────────────────────────────────

cmd_user_info() {
  local username="" json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) username="${1#u/}"; shift ;;
    esac
  done

  [[ -z "$username" ]] && die "Usage: reddit.sh user info <username>"

  local response
  response=$(api_get "user/${username}/about?raw_json=1")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  local data
  data=$(echo "$response" | jq '.data')

  local name post_karma comment_karma total_karma created is_gold is_mod verified
  name=$(echo "$data" | jq -r '.name')
  post_karma=$(echo "$data" | jq -r '.link_karma')
  comment_karma=$(echo "$data" | jq -r '.comment_karma')
  total_karma=$(echo "$data" | jq -r '.total_karma // 0')
  created=$(echo "$data" | jq -r '.created_utc | floor')
  is_gold=$(echo "$data" | jq -r '.is_gold')
  is_mod=$(echo "$data" | jq -r '.is_mod')
  verified=$(echo "$data" | jq -r '.verified')

  local badges=""
  [[ "$is_gold" == "true" ]] && badges+="${YELLOW}[Premium]${RESET} "
  [[ "$is_mod" == "true" ]] && badges+="${GREEN}[Mod]${RESET} "
  [[ "$verified" == "true" ]] && badges+="${CYAN}[Verified]${RESET} "

  echo -e "${BOLD}u/${name}${RESET} ${badges}"
  echo -e "  Post Karma:    ${BOLD}$(format_number "$post_karma")${RESET}"
  echo -e "  Comment Karma: ${BOLD}$(format_number "$comment_karma")${RESET}"
  echo -e "  Total Karma:   ${BOLD}$(format_number "$total_karma")${RESET}"
  echo -e "  Account Age:   ${DIM}$(time_ago "$created")${RESET}"

  local bio
  bio=$(echo "$data" | jq -r '.subreddit.public_description // empty')
  [[ -n "$bio" ]] && echo -e "\n  ${bio}"
}

cmd_user_posts() {
  local username="" limit=25 after="" json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -l|--limit) limit="$2"; shift 2 ;;
      --after) after="$2"; shift 2 ;;
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) username="${1#u/}"; shift ;;
    esac
  done

  [[ -z "$username" ]] && die "Usage: reddit.sh user posts <username>"

  local qs="raw_json=1&limit=${limit}"
  [[ -n "$after" ]] && qs+="&after=${after}"

  local response
  response=$(api_get "user/${username}/submitted?${qs}")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  echo -e "${BOLD}Posts by u/${username}${RESET}"
  echo ""

  local count
  count=$(echo "$response" | jq '.data.children | length')
  for (( i=0; i<count; i++ )); do
    print_post "$(echo "$response" | jq ".data.children[$i].data")" "$(( i + 1 ))"
  done

  local after_cursor
  after_cursor=$(echo "$response" | jq -r '.data.after // empty')
  [[ -n "$after_cursor" ]] && echo -e "${DIM}Next page: --after ${after_cursor}${RESET}"
}

cmd_user_comments() {
  local username="" limit=25 after="" json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -l|--limit) limit="$2"; shift 2 ;;
      --after) after="$2"; shift 2 ;;
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) username="${1#u/}"; shift ;;
    esac
  done

  [[ -z "$username" ]] && die "Usage: reddit.sh user comments <username>"

  local qs="raw_json=1&limit=${limit}"
  [[ -n "$after" ]] && qs+="&after=${after}"

  local response
  response=$(api_get "user/${username}/comments?${qs}")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  echo -e "${BOLD}Comments by u/${username}${RESET}"
  echo ""

  local count
  count=$(echo "$response" | jq '.data.children | length')
  for (( i=0; i<count; i++ )); do
    local data
    data=$(echo "$response" | jq ".data.children[$i].data")
    local subreddit link_title
    subreddit=$(echo "$data" | jq -r '.subreddit_name_prefixed')
    link_title=$(echo "$data" | jq -r '.link_title')
    echo -e "${DIM}in ${subreddit} on \"${link_title}\"${RESET}"
    print_comment "$data" 0
  done

  local after_cursor
  after_cursor=$(echo "$response" | jq -r '.data.after // empty')
  [[ -n "$after_cursor" ]] && echo -e "${DIM}Next page: --after ${after_cursor}${RESET}"
}

# ─── inbox ───────────────────────────────────────────────────────────────────

cmd_inbox_list() {
  local limit=25 after="" json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -l|--limit) limit="$2"; shift 2 ;;
      --after) after="$2"; shift 2 ;;
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) shift ;;
    esac
  done

  local qs="raw_json=1&limit=${limit}"
  [[ -n "$after" ]] && qs+="&after=${after}"

  local response
  response=$(api_get "message/inbox?${qs}")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  echo -e "${BOLD}Inbox${RESET}"
  echo ""

  local count
  count=$(echo "$response" | jq '.data.children | length')

  if (( count == 0 )); then
    echo -e "${DIM}No messages${RESET}"
    return
  fi

  for (( i=0; i<count; i++ )); do
    local data
    data=$(echo "$response" | jq ".data.children[$i].data")

    local author subject body created is_new
    author=$(echo "$data" | jq -r '.author // .dest // "unknown"')
    subject=$(echo "$data" | jq -r '.subject // "(no subject)"')
    body=$(echo "$data" | jq -r '.body // ""')
    created=$(echo "$data" | jq -r '.created_utc | floor')
    is_new=$(echo "$data" | jq -r '.new')

    local badge=""
    [[ "$is_new" == "true" ]] && badge="${RED}[NEW]${RESET} "

    echo -e "${badge}${BOLD}${subject}${RESET}"
    echo -e "  ${BLUE}u/${author}${RESET} · ${DIM}$(time_ago "$created")${RESET}"
    # Truncate body
    local truncated
    truncated=$(echo "$body" | head -3)
    echo -e "  ${truncated}"
    echo ""
  done
}

cmd_inbox_unread() {
  local limit=25 json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -l|--limit) limit="$2"; shift 2 ;;
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) shift ;;
    esac
  done

  local response
  response=$(api_get "message/unread?raw_json=1&limit=${limit}")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  echo -e "${BOLD}Unread Messages${RESET}"
  echo ""

  local count
  count=$(echo "$response" | jq '.data.children | length')

  if (( count == 0 )); then
    echo -e "${DIM}No unread messages${RESET}"
    return
  fi

  for (( i=0; i<count; i++ )); do
    local data
    data=$(echo "$response" | jq ".data.children[$i].data")

    local author subject body created
    author=$(echo "$data" | jq -r '.author // .dest // "unknown"')
    subject=$(echo "$data" | jq -r '.subject // "(no subject)"')
    body=$(echo "$data" | jq -r '.body // ""')
    created=$(echo "$data" | jq -r '.created_utc | floor')

    echo -e "${RED}[NEW]${RESET} ${BOLD}${subject}${RESET}"
    echo -e "  ${BLUE}u/${author}${RESET} · ${DIM}$(time_ago "$created")${RESET}"
    echo -e "  $(echo "$body" | head -3)"
    echo ""
  done
}

cmd_inbox_send() {
  local to="" subject="" body=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --to) to="${2#u/}"; shift 2 ;;
      --subject) subject="$2"; shift 2 ;;
      --body) body="$2"; shift 2 ;;
      -*) die "Unknown option: $1" ;;
      *) shift ;;
    esac
  done

  [[ -z "$to" ]] && to=$(prompt_input "To (username)")
  [[ -z "$subject" ]] && subject=$(prompt_input "Subject")
  [[ -z "$body" ]] && body=$(prompt_editor)

  api_post "api/compose" \
    -d "to=${to}&subject=$(urlencode "$subject")&text=$(urlencode "$body")&api_type=json" >/dev/null

  echo -e "${GREEN}✓ Message sent to u/${to}${RESET}"
}

cmd_inbox_read_all() {
  api_post "api/read_all_messages" >/dev/null
  echo -e "${GREEN}✓ All messages marked as read${RESET}"
}

# ─── save / unsave / saved ──────────────────────────────────────────────────

cmd_save() {
  local id="$1"
  [[ -z "$id" ]] && die "Usage: reddit.sh save <id>"
  [[ ! "$id" =~ ^t[0-9]_ ]] && id="t3_${id}"
  api_post "api/save" -d "id=${id}" >/dev/null
  echo -e "${GREEN}✓ Saved${RESET}"
}

cmd_unsave() {
  local id="$1"
  [[ -z "$id" ]] && die "Usage: reddit.sh unsave <id>"
  [[ ! "$id" =~ ^t[0-9]_ ]] && id="t3_${id}"
  api_post "api/unsave" -d "id=${id}" >/dev/null
  echo -e "${GREEN}✓ Unsaved${RESET}"
}

cmd_saved() {
  local limit=25 after="" json_mode=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -l|--limit) limit="$2"; shift 2 ;;
      --after) after="$2"; shift 2 ;;
      --json) json_mode=true; shift ;;
      -*) die "Unknown option: $1" ;;
      *) shift ;;
    esac
  done

  local username
  username=$(config_get username)

  local qs="raw_json=1&limit=${limit}"
  [[ -n "$after" ]] && qs+="&after=${after}"

  local response
  response=$(api_get "user/${username}/saved?${qs}")

  if [[ "$json_mode" == true ]]; then
    echo "$response" | jq .
    return
  fi

  echo -e "${BOLD}Saved Items${RESET}"
  echo ""

  local count
  count=$(echo "$response" | jq '.data.children | length')

  for (( i=0; i<count; i++ )); do
    local kind
    kind=$(echo "$response" | jq -r ".data.children[$i].kind")
    local data
    data=$(echo "$response" | jq ".data.children[$i].data")

    if [[ "$kind" == "t3" ]]; then
      print_post "$data" "$(( i + 1 ))"
    elif [[ "$kind" == "t1" ]]; then
      local subreddit link_title
      subreddit=$(echo "$data" | jq -r '.subreddit_name_prefixed')
      link_title=$(echo "$data" | jq -r '.link_title')
      echo -e "${DIM}$(( i + 1 )). Comment in ${subreddit} on \"${link_title}\"${RESET}"
      print_comment "$data" 0
    fi
  done

  local after_cursor
  after_cursor=$(echo "$response" | jq -r '.data.after // empty')
  [[ -n "$after_cursor" ]] && echo -e "${DIM}Next page: --after ${after_cursor}${RESET}"
}

# ─── open ────────────────────────────────────────────────────────────────────

cmd_open() {
  local id="$1"
  [[ -z "$id" ]] && die "Usage: reddit.sh open <id>"

  local url
  if [[ "$id" =~ ^t1_ ]] || [[ "$id" =~ ^t3_ ]]; then
    # Fetch the permalink via API
    local info
    info=$(api_get "api/info?id=${id}&raw_json=1")
    url=$(echo "$info" | jq -r '.data.children[0].data.permalink // empty')
    [[ -n "$url" ]] && url="https://www.reddit.com${url}"
  else
    url="https://www.reddit.com/comments/${id}"
  fi

  [[ -z "$url" ]] && die "Could not resolve URL for: $id"

  echo -e "${DIM}Opening: ${url}${RESET}"
  if command -v open >/dev/null 2>&1; then
    open "$url"
  elif command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$url"
  else
    echo "$url"
  fi
}

# ═══════════════════════════════════════════════════════════════════════════
# HELP
# ═══════════════════════════════════════════════════════════════════════════

show_help() {
  cat <<'HELP'
reddit.sh — Reddit CLI (pure Bash)

USAGE:
  reddit.sh <command> [subcommand] [options]

COMMANDS:
  auth login              Authenticate with Reddit
  auth logout             Revoke tokens and log out
  auth status             Show authentication status

  browse [subreddit]      Browse posts (frontpage or subreddit)
    -s, --sort <sort>       hot, new, top, rising, best, controversial (default: hot)
    -t, --time <time>       hour, day, week, month, year, all
    -l, --limit <n>         Number of posts (default: 25, max: 100)
    --after <cursor>        Pagination cursor

  hot/new/top/rising/best/controversial [subreddit]
                          Sort shortcuts for browse

  search <query>          Search Reddit
    -r, --subreddit <name>  Restrict to subreddit
    -s, --sort <sort>       relevance, hot, top, new, comments
    -t, --time <time>       Time filter
    -l, --limit <n>         Number of results
    --type <type>           sr, link, user (comma-separated)

  post show <id>          View a post with comments
    -s, --sort <sort>       Comment sort (confidence, top, new, etc.)
    -d, --depth <n>         Max comment depth (default: 5)
  post submit             Submit a new post
    --subreddit <name>      Target subreddit
    --title <title>         Post title
    --kind <self|link>      Post type
    --text <text>           Self-post body
    --url <url>             Link URL
  post edit <id>          Edit a self-post
  post delete <id>        Delete a post

  comment <post-id>       Comment on a post
    --text <text>           Comment text (or opens editor)

  reply <comment-id>      Reply to a comment
    --text <text>           Reply text (or opens editor)

  vote up|down|clear <id> Vote on a post or comment

  sub info <name>         Show subreddit information
  sub join <name>         Subscribe to a subreddit
  sub leave <name>        Unsubscribe from a subreddit
  sub list                List your subscriptions

  user info <username>    View user profile
  user posts <username>   View user's posts
  user comments <username> View user's comments

  inbox list              Show inbox messages
  inbox unread            Show unread messages
  inbox send              Send a private message
    --to <username>         Recipient
    --subject <subject>     Message subject
    --body <body>           Message body (or opens editor)
  inbox read-all          Mark all messages as read

  save <id>               Save a post or comment
  unsave <id>             Unsave a post or comment
  saved                   List saved items

  open <id>               Open post/comment in browser

  --json                  Output raw JSON (available on most commands)
  --version               Show version
  --help                  Show this help

DEPENDENCIES:
  curl, jq, python3 (for URL encoding)

SETUP:
  1. Go to https://www.reddit.com/prefs/apps/
  2. Create a "script" type application
  3. Run: reddit.sh auth login
HELP
}

# ═══════════════════════════════════════════════════════════════════════════
# MAIN ROUTER
# ═══════════════════════════════════════════════════════════════════════════

main() {
  check_deps

  if [[ $# -eq 0 ]]; then
    show_help
    exit 0
  fi

  local cmd="$1"; shift

  case "$cmd" in
    --help|-h|help)
      show_help ;;
    --version|-v|version)
      echo "reddit.sh v${VERSION}" ;;

    auth)
      local sub="${1:-}"; shift 2>/dev/null || true
      case "$sub" in
        login)    cmd_auth_login ;;
        logout)   cmd_auth_logout ;;
        status)   cmd_auth_status ;;
        *)        die "Usage: reddit.sh auth <login|logout|status>" ;;
      esac ;;

    browse)   cmd_browse "$@" ;;

    hot|new|top|rising|best|controversial)
      cmd_browse -s "$cmd" "$@" ;;

    search)   cmd_search "$@" ;;

    post)
      local sub="${1:-}"; shift 2>/dev/null || true
      case "$sub" in
        show)     cmd_post_show "$@" ;;
        submit)   cmd_post_submit "$@" ;;
        edit)     cmd_post_edit "$@" ;;
        delete)   cmd_post_delete "$@" ;;
        *)        die "Usage: reddit.sh post <show|submit|edit|delete>" ;;
      esac ;;

    comment)  cmd_comment "$@" ;;
    reply)    cmd_reply "$@" ;;

    vote)
      local direction="${1:-}"; shift 2>/dev/null || true
      cmd_vote "$direction" "$@" ;;

    sub)
      local sub="${1:-}"; shift 2>/dev/null || true
      case "$sub" in
        info)     cmd_sub_info "$@" ;;
        join)     cmd_sub_join "$@" ;;
        leave)    cmd_sub_leave "$@" ;;
        list)     cmd_sub_list "$@" ;;
        *)        die "Usage: reddit.sh sub <info|join|leave|list>" ;;
      esac ;;

    user)
      local sub="${1:-}"; shift 2>/dev/null || true
      case "$sub" in
        info)     cmd_user_info "$@" ;;
        posts)    cmd_user_posts "$@" ;;
        comments) cmd_user_comments "$@" ;;
        # Shortcut: reddit.sh user <username> => user info <username>
        *)        cmd_user_info "$sub" "$@" ;;
      esac ;;

    inbox)
      local sub="${1:-}"; shift 2>/dev/null || true
      case "$sub" in
        list)     cmd_inbox_list "$@" ;;
        unread)   cmd_inbox_unread "$@" ;;
        send)     cmd_inbox_send "$@" ;;
        read-all) cmd_inbox_read_all ;;
        *)        die "Usage: reddit.sh inbox <list|unread|send|read-all>" ;;
      esac ;;

    save)     cmd_save "${1:-}" ;;
    unsave)   cmd_unsave "${1:-}" ;;
    saved)    cmd_saved "$@" ;;
    open)     cmd_open "${1:-}" ;;

    *)
      die "Unknown command: $cmd. Run 'reddit.sh --help' for usage." ;;
  esac
}

main "$@"
