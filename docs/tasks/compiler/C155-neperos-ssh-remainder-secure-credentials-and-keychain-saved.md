# C155 — NeperOS SSH remainder: Secure credentials and Keychain, saved hosts, port forwarding, SFTP, keys

| field | value |
|---|---|
| category | compiler / NeperOS |
| score | 0.50 of 1 |
| queue position | 153 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Split from C120 (D2406): the SSH app opens a live session (password login, host key confirmation for the run, a terminal grid). Acceptance: (1) the password and ed25519 keys kept in Secure (C116) behind the master password, a Keychain tab to create and import keys, and key login from the app; (2) known hosts and saved hosts kept in storage (C125) with groups, tags and snippets, and a host key changed after it was saved refused; (3) Esc, Ctrl and a symbols row on the keyboard, a monospaced face and a scrollback view, the terminal answering cursor position requests; (4) port forwarding (local and remote) and SFTP (browse, download, upload); (5) aes-gcm and rekeying in e.net.ssh; (6) a fixture on QEMU against an OpenSSH server in WSL or a container. PART (D4104): saved hosts, trusted host keys on disk, changed key refused, AES-GCM and rekey in e.net.ssh; ssh_saved, ssh_saved_again, ssh_trust, ssh_trust_again, ssh_changed pass. Missing: keys in Secure/Keychain, port forwarding, SFTP, terminal key row and scrollback. PART (D5101-D5103): e.net.ssh subsystem and direct-tcpip verified by net_ssh against asyncssh; ssh_keys_novault/ssh_keys_vault pass; ssh_sftp, ssh_key, ssh_terminal_keys unrun on QEMU. Remaining: port forwarding screen, OpenSSH key import.

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Verification

- Every named fixture above must keep passing; add one fixture per checklist line (README §Fixture template).
- Both suites: `tests/selfhost/run.ps1` on Windows, `tests/selfhost/run.sh` on Linux through WSL (README §Build and verify).
- `python scripts/render_progress.py` must run clean after the queue edit.

## Session procedure

1. Read `docs/tasks/README.md` once: model limits, repository traps, the build and
   verification commands, the fixture template.
2. Pick **one** line of the remaining checklist above. Do not attempt the whole item.
3. Read the anchors listed here by line range (`git grep -n IDENT FILE`, then
   `sed -n 'A,Bp' FILE`), never a whole file over 120 KB.
4. Write the change, the fixture, and both runner entries (`tests/selfhost/run.ps1`
   and `run.sh`) in the same increment.
5. Build and run both suites (README). A green C-bootstrap build proves nothing on its
   own; the self-hosted stage must build and stage 2 must equal stage 3.
6. Append `## D<n> — <title>` to `docs/decisions.md` for any design choice.
7. Update this item's `score` and `evidence` in `docs/work-queue.json`: append the new sentence to the evidence and keep the `Not yet:` clause truthful. Run `python scripts/render_progress.py` and commit only the touched paths.
