# Configuration

| Setting | Where |
| --- | --- |
| Hosts and host options | `~/.config/workhorses/hosts` |
| What each host gets | `~/.config/workhorses/tools` |
| Your own recipes | `~/.config/workhorses/recipes/` |
| Facts for Claude that no record shows | `~/.config/workhorses/notes` |
| Sudo passwords, for `sync.sh` | `~/.config/workhorses/sudo-password`, an executable |
| Another config folder | `WORKHORSES_CONFIG_DIR`, read by `wh`, `sync.sh` and the policy |
| The largest first copy `wh` sends through Tailscale | `WORKHORSES_TAILSCALE_FIRST_COPY_MB`, in MB, 1024 by default |
| Each host's last record | `~/.local/state/workhorses/manifests/<host>`, or `WORKHORSES_STATE_DIR` |
