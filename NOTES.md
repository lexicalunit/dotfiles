# Notes

## Block VS Code's agent-plugins sync

VS Code's built-in agent host copies MCP server configs (including API keys) and extension skills into `~/.vscode/agent-plugins/` for the Copilot CLI agent. `chat.disableAIFeatures` and `chat.plugins.enabled` don't stop it (checked against VS Code 1.147), so block it at the filesystem level with an empty, read-only, immutable folder:

```sh
mkdir ~/.vscode/agent-plugins
chmod 555 ~/.vscode/agent-plugins
chflags uchg ~/.vscode/agent-plugins
```

`chmod 555` stops files from being created inside. `chflags uchg` stops the folder from being deleted or renamed, even by processes running as you. Only root can clear it.

Check: `ls -ldO ~/.vscode/agent-plugins` should show `uchg`.

Undo:

```sh
chflags nouchg ~/.vscode/agent-plugins
chmod 755 ~/.vscode/agent-plugins
```
