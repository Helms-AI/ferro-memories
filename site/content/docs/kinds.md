# Six kinds of memory

The kind decides which questions find a memory.

| Kind | Use it for | Example |
|---|---|---|
| `Decision` | A choice and its reason | Prices are whole cents |
| `Architecture` | How the parts fit together | Checkout never calls the bank directly |
| `FixPlaybook` | An error and what cures it | Recompute the plugger.lock digests |
| `Gotcha` | A trap that is easy to fall into | The tax table loads once |
| `Preference` | How you want things done | Import types from shop.types |
| `OpenThread` | A question without an answer yet | Sessions expire during checkout |

## Two shortcuts

`why` looks only at decisions and architecture:

```sh
ferro-memories why --query src/cart.ferro
```

`fix` looks only at fixes and gotchas:

```sh
ferro-memories fix --query G004
```

## Write one that helps

- Put the answer in the title. “Prices are whole cents” works. “Notes on prices” does not.
- Give the reason in the summary, in one or two sentences.
- Name the file with `--path`, and the error code with `--error-sig`.

## Replace one

```sh
ferro-memories supersede --old-id atom_387fe051 \
  --title "Prices are whole cents, in i64" \
  --summary "Store every price as i64 cents, because refunds are negative."
```

The old memory is marked `orphaned`, so it stops being trusted.

## Turn one into a rule

When a memory should always apply, draft a rule file from it:

```sh
ferro-memories graduate --id atom_aee106ec
```

This only prints the rule. Add `--write --repo <folder>` to save it under `.rules/`.
