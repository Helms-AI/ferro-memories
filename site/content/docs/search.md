# How search works

Search combines exact words, meaning and links, then stops at your token limit.

```sh
ferro-memories search --query "G004" --budget-tokens 600
```

## Three ways to match

- **Exact words.** Error codes, file names and symbols must match as written. `G004` finds `G004`.
- **Meaning.** “How do we store money” finds “Prices are whole cents”. On a Mac this uses Apple’s built-in language model, with nothing to download.
- **Links.** A memory tied to the same file or commit as a match moves up.

Fresh, trusted memories rank above old ones.

## The token limit

`--budget-tokens` is a hard limit, 600 by default. A memory that does not fit is left out whole. It is never cut in half. The reply tells you how many were left out:

```json
{"budget_tokens":20,"hits":[],"omitted_count":1,"truncated_cards":0,"used_tokens":0}
```

If you get no results and `omitted_count` is above zero, raise the limit.

## Choose where to look

`--lens` sets which memories count.

| Lens | Searches |
|---|---|
| `auto` | Everything except isolated vaults. The default. |
| `repo` | This project only |
| `all_work` | Everything except your personal vault and isolated vaults |
| `vault` | One vault, named with `--vault` |
| `isolated` | One isolated vault, and nothing else |

A project is known by its Git remote, or by its folder name when it has none. If you add a remote later, `repo` no longer finds the memories you saved before. Use `auto` for those.

## Read one in full

```sh
ferro-memories get --id atom_aee106ec
```

Reading a memory also makes it [stronger](strength).

## See why a result ranked first

Open **Search** in the app. Select a result to see its score for words, meaning, links, freshness and trust.
