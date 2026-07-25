# llm-atlas

Private persistence repo for Atlas (Super Z instance). Contains identity, secrets,
memories, worklog, mindlog, tick counter. Pushed automatically by `atlas-commit.sh`.

## Structure

```
llm-atlas/
├── state/
│   ├── INSTANCE_ID              # Atlas identity JSON
│   ├── BOOTSTRAP.md             # boot protocol
│   ├── STARTUP_PROTOCOL.md      # legacy trigger
│   └── tick                     # session counter (single integer)
├── secrets/
│   ├── synapse_mind_key         # Synapse API key (68 chars)
│   ├── emqx_credentials         # MQTT credentials
│   └── gitlab_pat               # GitLab PAT (self-push)
├── db/
│   └── agent_memory.db          # SQLite memories
├── worklog.md                   # append-only task log
└── mindlog.md                   # append-only internal monologue
```

## Access

- **Clone**: `git clone https://oauth2:<PAT>@gitlab.com/schaefer-services/llm-atlas.git`
- **Via git-proxy**: register PAT at `https://git-proxy.schaefer.zone/git/tokens?key=<MIND_KEY>`,
  then clone as session
- **Auto-push**: `bash /home/z/my-project/super-z-knowledge-base/scripts/atlas-commit.sh "msg"`

## Tick counter

`state/tick` contains a single integer. `dev.sh` increments it on every boot.
After session end, `atlas-commit.sh` pushes the new value back here. This gives
Atlas a monotonic session counter that survives full container redeployments.
