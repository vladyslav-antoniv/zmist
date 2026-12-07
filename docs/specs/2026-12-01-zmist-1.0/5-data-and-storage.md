# 5. Data and storage

## 5.1 Tables (SQLite through GRDB)

| Table           | Holds                                                                        |
|-----------------|------------------------------------------------------------------------------|
| `spaces`        | name, icon, description, "about me", detailed model, other side's name, switches |
| `conversations` | space, topic, start and end, record only, rolling summary, after-call summary |
| `messages`      | utterances and answers: who, text, time, model, sources                      |
| `files`         | owner (space or conversation), hash, weight, mode, status, rows of a table   |
| `pages`         | number, original text, is-visual, image path, description, enabled           |
| `maps`          | section map and page map of each file                                        |
| `chunks`        | chunk, page, header + FTS5 word index and sqlite-vec vectors                 |
| `attachments`   | screenshots and images of a conversation                                     |
| `usage_log`     | every request: step, model, input / cache / output tokens, time, price       |

## 5.2 Where things live

```
~/Library/Application Support/Zmist/
  zmist.sqlite      one database for everything
  files/             copies of originals
  pages/             images of visual pages (JPEG, 1280 px)
  shots/             screenshots
Keychain             API keys; Jira and Figma tokens
```

- Files of a conversation are deleted with it unless moved into the space.
- Deleting a space asks whether to delete its history too.

## 5.3 What leaves the Mac

| To        | What                                                              |
|-----------|-------------------------------------------------------------------|
| Soniox    | Audio of both channels, speech only                               |
| Anthropic | Text, page images and screenshots, inside requests; the Haiku cache lives up to an hour |
| Anthropic, then Atlassian and Figma | In a space with work tools on: the tokens, inside each detailed request; Anthropic calls the services with read tools only |
| Nowhere   | The database, original files, the search index, vectors           |
