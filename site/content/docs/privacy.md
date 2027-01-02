# Privacy and secrets

Your memories stay in one folder on your Mac unless you share them.

## What is stored

`~/.ferro-memories` holds a database and a log of commands. It is not encrypted by FerroMemories, so protect it as you protect your source code. FileVault covers it if you have that on.

## Secrets are removed first

Before anything is saved, known secret formats are replaced. We saved a memory that held two sample keys. This is what was stored:

```text
Use [REDACTED:AWS_KEY] and [REDACTED:GH_TOKEN] to deploy
```

It knows AWS keys, GitHub tokens, common API keys, JWTs and PEM files. It cannot know a password that looks like an ordinary word, so do not save those.

## What can leave

- Raw sessions never do. They are in [ring 0](sharing#the-four-rings), and sharing them fails.
- Finished memories leave only after you approve each one and push.
- The number lists that search uses are never sent.

## Models

Search uses Apple’s language model on your Mac. If you choose an online service for this in the app, your text goes to that service. That is off by default, and the key is kept in the Keychain.
