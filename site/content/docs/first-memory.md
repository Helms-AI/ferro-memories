# Save and find your first memory

Three commands show the whole idea.

## Save one

Run this inside a project that uses Git:

```sh
ferro-memories remember --kind Decision \
  --title "Prices are whole cents" \
  --summary "Store every price as i64 cents. Refunds are negative, and floating point loses cents." \
  --path src/cart.ferro
```

The reply is JSON. It includes the `id` of the memory, and the commit that was current when you saved it.

Name the file with `--path`. Without it, the app cannot tell you later that the file [changed](freshness).

## Find it

Ask in your own words:

```sh
ferro-memories search --query "how do we store money"
```

The word “money” is not in the memory. Search finds it by meaning.

## Let your agent find it

Ask for the short cue that an agent gets when it opens a file:

```sh
ferro-memories briefing --file src/cart.ferro
```

```json
{"budget_tokens":150,"cards":["[Decision · fresh] Prices are whole cents"],"ok":true}
```

The cue is titles only, in 150 tokens or fewer. The agent asks for the rest when it needs it.

## Next

- [Connect your agent](connect), so that it does this for you.
- [See the six kinds of memory](kinds).
