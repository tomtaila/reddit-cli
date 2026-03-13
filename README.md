# Reddit CLI

A pure Bash Reddit client — browse, search, post, comment, vote, and manage your Reddit account entirely from the terminal.

## Features

- Browse subreddits (hot, new, top, rising)
- Search posts and subreddits
- View posts with threaded comments
- Submit posts (self/link), comment, and reply
- Vote, save/unsave, and open posts in browser
- Manage subscriptions
- Inbox and private messages
- Raw JSON output for scripting (`--json`)

## Requirements

- `bash` (4.0+)
- `curl`
- `jq`
- `python3`

## Setup

1. Create a Reddit "script" type app at https://www.reddit.com/prefs/apps/
2. Authenticate using one of two methods:

### Environment Variables

```bash
export REDDIT_CLIENT_ID="your_client_id"
export REDDIT_CLIENT_SECRET="your_client_secret"
export REDDIT_USERNAME="your_username"
export REDDIT_PASSWORD="your_password"
```

### Interactive Login

```bash
./scripts/reddit.sh auth login
```

Credentials are stored in `~/.config/reddit-cli/config.json` (chmod 600). Tokens auto-refresh when expired.

## Usage

```bash
# Browse
./scripts/reddit.sh browse programming          # r/programming, hot
./scripts/reddit.sh top askreddit -t week        # top posts this week
./scripts/reddit.sh browse -l 10                 # limit to 10

# Search
./scripts/reddit.sh search "rust programming"
./scripts/reddit.sh search "best practices" -r golang -s top -t year

# View a post with comments
./scripts/reddit.sh post show <post-id>
./scripts/reddit.sh post show <id> -s top -d 3  # sort by top, depth 3

# Post & interact
./scripts/reddit.sh post submit --subreddit test --title "Hello" --kind self --text "Body"
./scripts/reddit.sh comment <post-id> --text "Great post!"
./scripts/reddit.sh reply <comment-id> --text "I agree"
./scripts/reddit.sh vote up <id>

# Subreddits
./scripts/reddit.sh sub info programming
./scripts/reddit.sh sub join rust
./scripts/reddit.sh sub list

# Users
./scripts/reddit.sh user info spez
./scripts/reddit.sh user posts spez

# Inbox
./scripts/reddit.sh inbox unread
./scripts/reddit.sh inbox send --to username --subject "Hi" --body "Message"

# Save & open
./scripts/reddit.sh save <id>
./scripts/reddit.sh saved
./scripts/reddit.sh open <id>
```

## Common Options

| Flag | Description |
|------|-------------|
| `--json` | Output raw JSON (pipe to `jq`) |
| `-l, --limit <n>` | Number of results (default 25, max 100) |
| `--after <cursor>` | Pagination cursor |

## License

MIT
