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

## Installation

```bash
git clone https://github.com/tomtaila/reddit-cli.git
cd reddit-cli
sudo ln -s "$(pwd)/scripts/reddit.sh" /usr/local/bin/reddit
```

This creates a `reddit` command available system-wide. To uninstall:

```bash
sudo rm /usr/local/bin/reddit
```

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
reddit auth login
```

Credentials are stored in `~/.config/reddit-cli/config.json` (chmod 600). Tokens auto-refresh when expired.

## Usage

```bash
# Browse
reddit browse programming          # r/programming, hot
reddit top askreddit -t week       # top posts this week
reddit browse -l 10                # limit to 10

# Search
reddit search "rust programming"
reddit search "best practices" -r golang -s top -t year

# View a post with comments
reddit post show <post-id>
reddit post show <id> -s top -d 3  # sort by top, depth 3

# Post & interact
reddit post submit --subreddit test --title "Hello" --kind self --text "Body"
reddit comment <post-id> --text "Great post!"
reddit reply <comment-id> --text "I agree"
reddit vote up <id>

# Subreddits
reddit sub info programming
reddit sub join rust
reddit sub list

# Users
reddit user info spez
reddit user posts spez

# Inbox
reddit inbox unread
reddit inbox send --to username --subject "Hi" --body "Message"

# Save & open
reddit save <id>
reddit saved
reddit open <id>
```

## Common Options

| Flag | Description |
|------|-------------|
| `--json` | Output raw JSON (pipe to `jq`) |
| `-l, --limit <n>` | Number of results (default 25, max 100) |
| `--after <cursor>` | Pagination cursor |

## License

MIT
