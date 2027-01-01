# Share memories

Send finished memories to your team through the Git remote you already use.

Nothing is sent until you approve it. Sharing is off until you run a command or select a button.

## The four rings

| Ring | Who | What may go there |
|---|---|---|
| 0 | This Mac only | Raw sessions, working notes |
| 1 | Your own Macs | Finished memories |
| 2 | Your team | Finished memories, with secrets removed |
| 3 | Everyone | Packs about a library, signed by its maintainer |

Save a private note with `--ring 0`. If anything tries to share it, the command fails:

```text
E_RING_VIOLATION: Ring 0 subconscious atom (atom_9f03b736) cannot leave the local node.
```

## Share one through Git

1. List what is waiting. `sleep` fills this list, or add one yourself with `--action stage --id <id>`.

   ```sh
   ferro-memories synapse --action airlock
   ```

2. Approve one, using its `atom_hash`:

   ```sh
   ferro-memories synapse --action approve --id blake3:17339a40…
   ```

3. Send the approved ones:

   ```sh
   ferro-memories synapse --action push
   ```

They go to `refs/ferro/memories` on your remote. Your branches are not touched. Anyone who can read the repository can read them, so think before you push to a public one.

## Get your team’s memories

```sh
ferro-memories synapse --action pull
ferro-memories synapse --action ask --query G004
```

`ask` searches what your team shared. In version 0.1.0, shared memories do not appear in the normal `search`. See [limits](limits).

## Other ways to send

The app also lists NATS, a direct link between two Macs, and your own cloud storage. We tested only Git for this page.
