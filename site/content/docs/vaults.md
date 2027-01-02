# Keep projects apart

A vault is a closed box of memories. An isolated vault never mixes with the rest.

## Use an isolated vault

Save client work in the vault that ships for it:

```sh
ferro-memories remember --kind Decision \
  --title "Client uses zebra pricing" \
  --summary "Zebra pricing for the client." \
  --vault isolated-client
```

A normal search does not find it. Neither does a search of all your work:

```sh
ferro-memories search --query zebra --lens all_work
```

Only this does:

```sh
ferro-memories search --query zebra --lens isolated --vault isolated-client
```

## See where a file would go

```sh
ferro-memories route-explain --path .env
```

The reply lists each rule that was tried. For `.env` the first one stops it:

```json
{"blocked":true,"blocked_reason":"E_SECRET_PATH_EXCLUDED","matched_layer":"hard_security_floor"}
```

## Set the rules for one project

Put a `.ferro-memories.toml` file at the top of the project and commit it, so that your team gets the same rules:

```toml
[policy]
default_vault = "shop"
max_ring = 1
ignore_globs = ["secrets/**"]
```

Then test it. Give the whole path, because the rules match on the project folder’s name:

```sh
ferro-memories route-explain --path "$PWD/secrets/prod.txt"
```

The reply says `E_PATH_IGNORED`. To ignore files without other rules, list them in `.memoriesignore` instead.

## The order of the rules

1. The security floor. It blocks secret files and cannot be turned off.
2. A `.ferro-memories.toml` file in the project.
3. Your own rules, from top to bottom.
4. The lens of the search.

Change your rules under **Vaults** in the app. The same screen has a simulator: type a path and see which rule decides.
