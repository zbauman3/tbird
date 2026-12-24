# Features and ideas

A place to collect features and ideas before they are explored. When we want to work on one, explore it and move it to [backlog.md](backlog.md).

## Editor

- Rich text editing with a core feature set very similar to Google Docs. See the [supported features](google-docs-features.md)

## Better text from dictation

- Dictation mode uses the recognizer that is quick and good at spoken punctuation, but it misses more sentence ends than Apple's other one (ADR-0022). Ideas: run both and take the sentence ends from the slower one, find sentence ends with a model, or try another speech-to-text engine

## Cleanup with Claude

- A "clean up" command that fixes mechanical mistakes, such as doubled punctuation and wrong spacing. It works as a button and as a voice command
- The user signs in with their Claude account. The command sends the text with a prepared prompt to Claude, or possibly another model, and puts the cleaned-up text back
- To work out when we explore it:
  - How signing in can work: whether an app like tbird can use a Claude account, or needs an API key
  - Whether it cleans the selection, the whole document, or either
  - How to keep formatting, and how to make sure that only mistakes change and not the wording
  - How the user sees and undoes the changes
  - How to make clear that this text leaves the Mac, unlike everything else in tbird so far

## Reusable foundations

- Generic building blocks that can be reused in future projects
