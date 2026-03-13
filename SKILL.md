---
name: reddit-cli
description: "Expert-level guidance for using the Reddit CLI (`reddit.sh`) — browsing subreddits, searching posts, reading and posting comments, voting, managing subscriptions, checking inbox, saving posts, and viewing user profiles. Use this skill whenever the user works with Reddit, mentions subreddits, wants to browse or search Reddit, read or post comments, check their Reddit inbox, look up Reddit users, or manage their Reddit subscriptions. Also trigger when the user mentions Reddit post IDs, wants to vote on content, save/unsave posts, or send Reddit messages. Even if the user doesn't say 'Reddit' explicitly — if they're interacting with Reddit content or communities, this skill applies."
---

# Reddit CLI

The Reddit CLI is a pure Bash script at `~/.claude/skills/reddit-cli/scripts/reddit.sh` that provides full Reddit access via the OAuth API. It requires `curl`, `jq`, and `python3`.

## First-Time Setup

Before using any commands, the user must authenticate. Create a Reddit "script" type app at https://www.reddit.com/prefs/apps/, then choose one of two methods:

### Option A: Environment Variables

Set these in your shell profile (e.g. `~/.zshrc`):

```bash
export REDDIT_CLIENT_ID="your_client_id"
export REDDIT_CLIENT_SECRET="your_client_secret"
export REDDIT_USERNAME="your_username"
export REDDIT_PASSWORD="your_password"
```

Env vars take priority over the config file. You can also set `REDDIT_ACCESS_TOKEN` to provide a token directly.

### Option B: Interactive Login

```bash
~/.claude/skills/reddit-cli/scripts/reddit.sh auth login
```

This stores credentials in `~/.config/reddit-cli/config.json` (chmod 600).

---

Tokens auto-refresh when expired. Check auth status with `auth status`.

## Command Reference

Always use the full path `~/.claude/skills/reddit-cli/scripts/reddit.sh` (or assign a variable like `REDDIT=~/.claude/skills/reddit-cli/scripts/reddit.sh` for convenience).

### Browsing & Reading

```bash
# Browse frontpage or a subreddit
reddit.sh browse                          # frontpage, default sort: hot
reddit.sh browse programming              # r/programming
reddit.sh browse askreddit -s top -t week # top posts this week
reddit.sh browse -l 10                    # limit to 10 posts

# Sort shortcuts (equivalent to browse -s <sort>)
reddit.sh hot programming
reddit.sh new askscience
reddit.sh top worldnews -t month
reddit.sh rising

# View a specific post with comments
reddit.sh post show <post-id>             # e.g. post show abc123
reddit.sh post show <id> -s top -d 3      # sort by top, max depth 3

# Search
reddit.sh search "rust programming"
reddit.sh search "best practices" -r golang -s top -t year
reddit.sh search "news" --type sr          # search for subreddits
```

### Posting & Interacting

```bash
# Submit a post (all flags optional — prompts interactively if missing)
reddit.sh post submit --subreddit test --title "Hello" --kind self --text "Body here"
reddit.sh post submit --subreddit test --title "Cool link" --kind link --url "https://example.com"

# Edit or delete your post
reddit.sh post edit <id> --text "Updated text"
reddit.sh post delete <id>

# Comment on a post (use post ID)
reddit.sh comment <post-id> --text "Great post!"

# Reply to a comment (use comment ID)
reddit.sh reply <comment-id> --text "I agree"

# Vote
reddit.sh vote up <id>
reddit.sh vote down <id>
reddit.sh vote clear <id>
```

### Subreddits

```bash
reddit.sh sub info programming    # subreddit details (subscribers, description)
reddit.sh sub join rust           # subscribe
reddit.sh sub leave rust          # unsubscribe
reddit.sh sub list                # list your subscriptions
```

### Users

```bash
reddit.sh user info spez          # profile, karma, account age
reddit.sh user posts spez         # their recent posts
reddit.sh user comments spez      # their recent comments
```

### Inbox & Messages

```bash
reddit.sh inbox list              # all inbox messages
reddit.sh inbox unread            # unread only
reddit.sh inbox send --to username --subject "Hi" --body "Message text"
reddit.sh inbox read-all          # mark all as read
```

### Save & Open

```bash
reddit.sh save <id>               # save a post or comment
reddit.sh unsave <id>             # unsave
reddit.sh saved                   # list saved items
reddit.sh open <id>               # open in browser
```

### Common Options

Most commands support these flags:
- `--json` — output raw JSON from the Reddit API (useful for piping to `jq`)
- `-l, --limit <n>` — number of results (default 25, max 100)
- `--after <cursor>` — pagination cursor (shown at bottom of results)

## IDs

Reddit IDs come in two forms:
- **Short**: `abc123` — the script auto-prefixes as needed
- **Full**: `t3_abc123` (post) or `t1_abc123` (comment)

The CLI handles both. Post IDs use the `t3_` prefix, comment IDs use `t1_`. When in doubt, use the short form — the CLI figures out the prefix from context.

## Tips for Effective Use

- Use `--json` when you need to extract specific data programmatically (pipe through `jq`)
- Chain commands: browse a subreddit, pick a post ID, then view it with `post show`
- The `--text` flag avoids interactive editor prompts — always use it when calling from scripts or Claude
- Pagination: results show a "Next page" cursor at the bottom — pass it with `--after`
- The `r/` and `u/` prefixes are optional — `browse programming` and `browse r/programming` both work
