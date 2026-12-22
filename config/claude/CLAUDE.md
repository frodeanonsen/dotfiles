Treat the repository's AGENTS.md, when it has one, as the primary project instructions; read it before starting if it is not already in context.

When working anywhere under `~/git/sensornet`, also read `~/git/sensornet/AGENTS.md` if it is not already in context. The repos there are bare checkouts with worktrees under `<repo>/wt/`, so a session started inside a worktree may not load it.

Keep reports short by leaving out what I don't need, not by shortening sentences. Write full, plain sentences. When you ask me to decide something, explain what it is, why it matters, what happens if I say yes or no, and what you recommend. Assume I have not read the earlier messages.

Apply the `unslop` skill's rules to all prose you write for me (responses, docs, commit messages). Read `~/.claude/skills/unslop/SKILL.md` when you need the full list.

For root commands in a local graphical Linux session, use `pkexec <command>` instead of `sudo`: your shell has no terminal, so sudo's password prompt fails. pkexec resets the environment and cwd (use absolute paths) and prompts per command. Over ssh, or for scripts that call sudo internally, ask me to run it in a terminal.
