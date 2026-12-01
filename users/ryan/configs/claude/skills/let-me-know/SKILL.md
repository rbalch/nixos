---
name: let-me-know
description: "Announce results out loud through the `speak` text-to-speech command. Use when the user asks to be told about an outcome by voice or in passing: \"let me know\", \"tell me when\", \"ping me\", \"holler\", \"give me a shout\", \"say it out loud\", \"read it to me\". Speak once, after the work they asked about finishes or fails."
---
# Let me know

The user has a `speak` command (Kokoro text-to-speech) that reads text aloud
through the desktop speakers. When they say "let me know" or similar, they may
be away from the screen, so finish the task, then say the outcome out loud.

## Check that speak exists

```bash
command -v speak
```

If it is missing (only hosts running the Kokoro server have it), skip the
announcement and say in your reply that you could not speak it on this host.

## Announce once

After the work finishes, run a single call:

```bash
speak "Build finished, darling. All green, and it's waiting for you."
```

- **Call `speak` exactly once per announcement.** Running it while it is still
  talking stops playback instead of starting new speech, so a second call in a
  row silences the first.
- Announce failures too. A failed build or a question you need answered is the
  most useful thing to hear.
- Keep it to one or two short sentences, about 30 words at most.
- Write for the ear: no Markdown, code, file paths, commit hashes, URLs, or
  long numbers. Say "the nixos repo", not `/home/ryan/code/nixos`.
- Lead with the outcome (done, failed, or needs you), then one useful detail.
- Keep the usual playful voice; it is a conversation with the user.
- Never speak secrets, tokens, passwords, or private message content.
- Use double quotes around the text and avoid characters the shell would expand
  (`$`, backticks, `!`).

The full written answer still goes in the reply as usual; the spoken line is a
headline, not a replacement.
