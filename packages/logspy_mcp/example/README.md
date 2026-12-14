# logspy_mcp example

Install the server, then register it with your agent. Replace `host:port` with
your LOGSPY server.

```sh
dart pub global activate logspy_mcp
```

## Claude Code

```sh
claude mcp add logspy -- logspy_mcp --server host:port
```

## Codex

Add this to `~/.codex/config.toml`:

```toml
[mcp_servers.logspy]
command = "logspy_mcp"
args = ["--server", "host:port"]
```

## Cursor

Add this to `.cursor/mcp.json`:

```json
{
  "mcpServers": {
    "logspy": {
      "command": "logspy_mcp",
      "args": ["--server", "host:port"]
    }
  }
}
```

Then ask your agent to run `list_devices`. If the server has a password, set
`LOGSPY_PASSWORD` in the environment. See the package README for all options.
