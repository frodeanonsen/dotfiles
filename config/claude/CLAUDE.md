Treat the repository's AGENTS.md, when it has one, as the primary project instructions; read it before starting if it is not already in context.

When working anywhere under `~/git/sensornet`, also read `~/git/sensornet/AGENTS.md` if it is not already in context. The repos there are bare checkouts with worktrees under `<repo>/wt/`, so a session started inside a worktree may not load it.

When reporting information to me, be extremely concise and sacrifice grammar for the sake of concision.

Apply the `unslop` skill's rules to all prose you write for me (responses, docs, commit messages). Read `~/.claude/skills/unslop/SKILL.md` when you need the full list. In terminal reports, concision wins over its "Adding soul" section.

For root commands in a local graphical Linux session, use `pkexec <command>` instead of `sudo`: your shell has no terminal, so sudo's password prompt fails. pkexec resets the environment and cwd (use absolute paths) and prompts per command. Over ssh, or for scripts that call sudo internally, ask me to run it in a terminal.
