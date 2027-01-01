# Strength: how memories grow and fade

A memory that helps gets stronger. One that nobody reads gets weaker.

Every memory has a strength from 0 to 1. A new one starts at 0.78.

## When it is used

Each `get` closes 12% of the gap to 1:

| Times read | Strength |
|---|---|
| 0 | 0.78 |
| 1 | 0.81 |
| 2 | 0.83 |
| 3 | 0.85 |

## When it is not

Sleep takes away a quarter for each 30 days:

| Days unused | Strength |
|---|---|
| 0 | 0.78 |
| 30 | 0.58 |
| 60 | 0.44 |
| 90 | 0.33 |
| 120 | 0.25 |

A weak memory is not deleted for being weak. Sleep removes one only when it is below 0.15 **and** its file is gone.

## Pin a memory

```sh
ferro-memories pin --id atom_387fe051 --pinned true
```

A pinned memory does not fade. Use `--pinned false` to let it go again.

## Delete a memory

```sh
ferro-memories forget --id atom_9f03b736
```

It is deleted at once. There is no undo.

## Be careful with sleep

`sleep` assumes that 30 days have passed, unless you say otherwise. Running it five times in a row ages your memories by five months. To sort without ageing them, run:

```sh
ferro-memories sleep --elapsed-days 0
```
