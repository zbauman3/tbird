# Google Docs features

A reference list of what Google Docs can do, to help decide what tbird's editor should include. Researched on 2026-12-23 from Google's help pages and release notes.

**Decided on 2026-12-23** (ADR-0008 to ADR-0010 in [adr.md](adr.md)): continuous scrolling only, no collaboration or comments, and Word files handled only at import and export. Basic tables, and one header and footer per document, are included. Images and reading aloud wait until later.

**Status:** draft for review. The "tbird" column includes those decisions. Everything else in it is a suggestion:

- **Core:** needed to write, format, and save an ordinary document
- **Later:** useful, but the editor works without it
- **Skip:** not planned, because it needs pages, collaboration, or Google's services

Features marked † come from general knowledge and were not confirmed in the sources.

## Contents

1. [Text formatting](#1-text-formatting)
2. [Paragraphs and styles](#2-paragraphs-and-styles)
3. [Lists](#3-lists)
4. [Editing and selection](#4-editing-and-selection)
5. [Find and replace](#5-find-and-replace)
6. [Page format](#6-page-format)
7. [Headers, footers, and references](#7-headers-footers-and-references)
8. [Structure and navigation](#8-structure-and-navigation)
9. [Tables](#9-tables)
10. [Images, drawings, and charts](#10-images-drawings-and-charts)
11. [Symbols, chips, and blocks](#11-symbols-chips-and-blocks)
12. [Writing tools](#12-writing-tools)
13. [Files, import, and export](#13-files-import-and-export)
14. [Comments, suggestions, and history](#14-comments-suggestions-and-history)
15. [Sharing and collaboration](#15-sharing-and-collaboration)
16. [Voice](#16-voice)
17. [Audio](#17-audio)
18. [Accessibility](#18-accessibility)
19. [View and interface](#19-view-and-interface)
20. [AI writing](#20-ai-writing)
21. [Extensions](#21-extensions)

## 1. Text formatting

| Feature | Details | tbird |
|---|---|---|
| Bold, italic, underline | | Core |
| Strikethrough | | Core |
| Font | Pick from a list, search by name, choose a weight | Core |
| Font size | Set a number, or step up and down | Core |
| Text color | | Core |
| Highlight color | | Core |
| Clear formatting | Back to the plain style | Core |
| Superscript and subscript | | Later |
| Capitalization | Lowercase, uppercase, title case | Later |
| Small caps | | Later |
| Letter spacing | Presets or a custom value | Later |
| Copy formatting | Copy the look of some text and apply it elsewhere | Later |
| Add more fonts | From Google's font library | Skip |

## 2. Paragraphs and styles

| Feature | Details | tbird |
|---|---|---|
| Paragraph styles | Normal text, title, subtitle, headings 1 to 6 | Core |
| Alignment | Left, center, right, justified | Core |
| Line spacing | Single, 1.15, 1.5, double, custom | Core |
| Space before and after | | Core |
| Increase and decrease indent | | Core |
| Update a style to match | Restyle one heading, and every heading like it changes | Later |
| Save default styles | Use the same styles in new documents, or reset them | Later |
| First-line and hanging indents | Exact values | Later |
| Move paragraph up or down | | Later |
| Borders and shading | Lines around a paragraph, background color, padding | Later |
| Keep with next, keep lines together | Controls how text splits across pages | Skip |
| Prevent single lines | Stops one line being left alone on a page | Skip |
| Text direction † | Left to right, or right to left | Later |

## 3. Lists

| Feature | Details | tbird |
|---|---|---|
| Bulleted list | | Core |
| Numbered list | | Core |
| Nested lists | Indent an item to make a list inside a list | Core |
| Checklist | With or without crossing out finished items | Core |
| Restart or continue numbering | Start from any number, or follow on from an earlier list | Later |
| Bullet and number styles | Including custom bullets | Later |
| Bullet color | | Later |
| Number prefix and suffix | | Later |

## 4. Editing and selection

| Feature | Details | tbird |
|---|---|---|
| Undo and redo | | Core |
| Cut, copy, paste | | Core |
| Paste without formatting | | Core |
| Select by character, word, line, or paragraph | | Core |
| Select all | | Core |
| Drag and drop text † | | Core |
| Repeat last action | | Later |
| Select several separate pieces of text | | Later |
| Select matching text | Every place the same text appears | Later |
| Select a list item, or a whole list level | | Later |
| Paste from Markdown, copy as Markdown | | Later |

## 5. Find and replace

| Feature | Details | tbird |
|---|---|---|
| Find | With next and previous | Core |
| Replace, replace all | | Core |
| Match case | | Core |
| Pattern matching | Regular expressions | Later |

## 6. Page format

Google Docs has two formats. **Pages** shows real pages, like Word. **Pageless** is one continuous page, and it turns off or hides most of this section.

| Feature | Details | tbird |
|---|---|---|
| Pageless format | Continuous scrolling, with narrow, medium, or wide text | Core |
| Pages format | Shows page edges and breaks | Skip |
| Page size, margins, orientation | | Skip |
| Page break | Also "page break before" as a paragraph setting | Skip |
| Page color | | Skip |
| Section breaks | Next page or continuous | Skip |
| Mixed portrait and landscape | By selection or section | Skip |
| Columns | Up to 3, with column breaks | Skip |
| Watermark | Text or image, repeated on every page | Skip |
| Line numbers | Whole document or one section, with restart options | Skip |
| Save as default page setup | | Skip |

## 7. Headers, footers, and references

| Feature | Details | tbird |
|---|---|---|
| Headers and footers | In tbird, one of each per document, repeated on every page only in print, PDF, and Word | Core |
| Different first page, or odd and even pages | Also different by section | Skip |
| Page numbers and page count | Can start on a chosen page or section | Skip |
| Footnotes | | Later |
| Captions | Numbered labels, such as "Figure 1", that renumber themselves. Added in November 2026 | Later |
| Cross-references and table of captions | Links to captions that update themselves. Added in November 2026 | Later |
| Citations and bibliography | MLA, APA, and Chicago, with lookup by web address or ISBN | Later |

## 8. Structure and navigation

| Feature | Details | tbird |
|---|---|---|
| Links | To the web, an email address, a heading, or a bookmark | Core |
| Document outline | Side panel built from headings. Click to jump | Core |
| Table of contents | Placed in the document, with a refresh button | Later |
| Bookmarks | Named places to link to | Later |
| Document tabs | Several tabs in one file, nested up to 3 levels | Later |
| Collapsible headings | Pageless format only | Later |
| Horizontal line | | Later |

## 9. Tables

| Feature | Details | tbird |
|---|---|---|
| Insert a table | Up to 20 by 20 when inserted | Core |
| Add and delete rows and columns | | Core |
| Resize rows and columns | Also make them all the same size | Core |
| Merge, unmerge, and split cells | | Later |
| Cell color, borders, padding, alignment | | Later |
| Move rows and columns | By dragging | Later |
| Sort rows | Ascending or descending | Later |
| Pinned header row | Repeats at the top of each page | Skip |
| Stop rows splitting across pages | | Skip |
| Table position | Left, center, right, or with text wrapped around it | Later |
| Table linked to a spreadsheet | From Google Sheets | Skip |

## 10. Images, drawings, and charts

| Feature | Details | tbird |
|---|---|---|
| Insert an image | From a file, by dragging, or by pasting | Later |
| Resize an image | | Later |
| Alt text | A description for screen readers | Later |
| Text wrapping | In line, wrap, break, behind, or in front | Later |
| Crop, rotate, replace | | Later |
| Color, brightness, contrast, transparency | | Later |
| Camera, web search, or web address | Other places to get images | Later |
| Drawings | Shapes, lines, text boxes, word art | Later |
| Charts | Bar, column, line, and pie, stored in Google Sheets | Skip |
| Cover image | Banner at the top, pageless only | Skip |
| Image placeholder | A blank spot to fill in later | Skip |

## 11. Symbols, chips, and blocks

| Feature | Details | tbird |
|---|---|---|
| Emoji | Search, or type a colon and a name | Core |
| Special characters | By category, by drawing them, or by code | Core |
| Insert menu while typing | Type "@" to add almost anything | Later |
| Date chip | Such as "@today" | Later |
| Dropdown | Pick from a set of options | Later |
| Equations | Math symbols, with typed shortcuts | Later |
| Code block | With color for many programming languages | Later |
| Reusable blocks | Save content to insert again. Work or school accounts only | Later |
| Variables | A value that updates everywhere it is used. Work or school accounts only | Later |
| People, file, place, and event chips | Linked to Google services | Skip |
| Ready-made blocks | Meeting notes, email draft, project trackers | Skip |
| Timer and stopwatch chips † | | Skip |

## 12. Writing tools

| Feature | Details | tbird |
|---|---|---|
| Spelling and grammar check | As you type, or step through the whole document | Core |
| Autocorrect | Spelling, capital letters, links, and smart quotes | Core |
| Personal dictionary | Words it should not mark as wrong | Core |
| Text shortcuts | Type a short form and it expands | Core |
| Word count | Pages, words, and characters, for the document or a selection | Core |
| Live word count | Shown while typing | Later |
| Dictionary lookup | | Later |
| Markdown while typing | Such as "# " for a heading | Later |
| Typing suggestions | Finishes sentences. Work or school accounts only | Later |
| Translate document | Makes a translated copy | Later |
| Compare documents | Shows the differences as suggested edits, including Word files | Later |

## 13. Files, import, and export

| Feature | Details | tbird |
|---|---|---|
| Automatic saving | | Core |
| New, open, rename, move, duplicate | | Core |
| Print | | Core |
| Export to PDF | | Core |
| Import and export Word | .docx. Google keeps tracked changes as suggestions, which tbird will not have | Core |
| Export to plain text | .txt | Core |
| Import † and export rich text | .rtf | Core |
| Import and export Markdown | .md files can also be edited directly, since October 2026 | Later |
| Export to web page | .html | Later |
| Export to OpenDocument | .odt | Later |
| Export to ebook | .epub | Later |
| Templates | More than 100 | Later |
| Email as an attachment † | | Later |
| Work offline | tbird does this by nature | Core |
| Publish to the web † | | Skip |

## 14. Comments, suggestions, and history

| Feature | Details | tbird |
|---|---|---|
| Version history | See and restore earlier versions, and see what changed | Core |
| Named versions | Up to 40 per document | Later |
| Comments | Attached to text or images. Reply, resolve, reopen, search | Skip |
| Suggesting mode | Edits show as proposals to accept or reject | Skip |
| Accept or reject all | With a preview | Skip |
| Emoji reactions | | Skip |
| Assign tasks in comments | Work or school accounts | Skip |

## 15. Sharing and collaboration

| Feature | Details | tbird |
|---|---|---|
| Share a file | On a Mac, the share menu covers this | Core |
| Several people editing at once | | Skip |
| Viewer, commenter, and editor access | | Skip |
| Notifications, activity, approvals † | Mostly work accounts | Skip |
| Signature requests | | Skip |

## 16. Voice

Google Docs has voice typing with a published list of commands. This is the closest existing match to tbird's write and edit modes.

### What people can say

| Area | Commands cover | tbird |
|---|---|---|
| Dictate | Speech to text in many languages, with alternatives for unclear words | Core |
| Punctuation | Period, comma, question mark, exclamation point, new line, new paragraph | Core |
| Select | A word or phrase by saying it, or the next or last few characters, words, lines, or paragraphs. Also all, matching text, list items, and none | Core |
| Delete, cut, copy, paste | "Delete" alone removes the word before the cursor. A word or phrase can be named | Core |
| Text style | Bold, italic, underline, strikethrough, super and subscript, case, color, highlight, size, clear | Core |
| Paragraph style | Headings, title, alignment, indent, single or double spacing | Core |
| Lists | Create, or add an item | Core |
| Move around | To the start or end of something, to the next or previous one, or by a number | Core |
| Jump to things | Next heading, link, list, image, table, footnote, misspelling, or formatting change | Later |
| Insert a header or footer | | Core |
| Insert other things | Link, bookmark, equation, footnote, line, table of contents. Google also covers comments and page breaks | Later |
| Tables | Create by size, add and remove rows and columns, leave the table | Core |
| Columns | 1 to 3, with column breaks | Skip |
| Scroll | Up and down | Core |
| Stop and resume | "Resume" jumps back to the end and keeps typing | Core |
| Help | Shows the list of commands | Core |

### Where tbird can do better

- **Sentences:** Google's list has no command for selecting, deleting, or moving by sentence. That was the first example we wrote down for tbird.
- **Separate modes:** Google mixes dictation and commands, so the words of a command can appear in the document for a moment.
- **Natural wording:** Google documents set phrases, in English only. tbird aims to understand loose wording.
- **Privacy:** the browser decides how speech is processed. In tbird it can stay on the Mac.
- **Coverage:** the list has nothing for find and replace, resizing images, resolving comments, or exporting. In tbird, voice should reach everything the menus can.

### Newer: Docs Live

A 2026 mobile feature for paid plans. The user talks freely, and Google's AI plans and drafts a document, then takes spoken changes such as "bold all the headings". It writes for the user instead of taking dictation. **Suggestion: Skip.**

## 17. Audio

| Feature | Details | tbird |
|---|---|---|
| Listen to the document | Read aloud, with a choice of voice and speed. Paid plans | Later |
| Listen to a summary | Paid plans | Skip |
| Audio button in the document | | Skip |

## 18. Accessibility

| Feature | Details | tbird |
|---|---|---|
| Screen reader support | Including spoken formatting and position in a table | Core |
| Keyboard access to everything | Shortcuts for almost every action | Core |
| Zoom | | Core |
| Move by heading, list, link, or table | From the keyboard | Later |
| Braille support | | Later |

## 19. View and interface

| Feature | Details | tbird |
|---|---|---|
| Toolbar | Common formatting | Core |
| Search the menus | Type what you want to do | Core |
| Full screen or hidden menus | | Core |
| Ruler | Drag to set margins and indents | Later |
| Show hidden characters | Spaces, breaks, and section breaks | Later |
| Viewing mode | Read without editing | Later |

## 20. AI writing

These need a paid Google plan and run on Google's servers.

| Feature | Details | tbird |
|---|---|---|
| Rewrite selected text | Rephrase, shorten, expand, change tone, summarize, turn into bullets | Later |
| Draft from a prompt | Can draw on the user's files and email | Skip |
| Match another document's style or format | | Skip |
| Create images | | Skip |
| Summarize comments and draft replies | | Skip |

## 21. Extensions

| Feature | Details | tbird |
|---|---|---|
| Add-ons | Tools made by others | Skip |
| Scripts | Automation with Apps Script. On a Mac, Shortcuts could fill this role | Later |

## Sources

- Google Docs help: [fonts and paragraphs](https://support.google.com/docs/answer/1663349), [headings and contents](https://support.google.com/docs/answer/116338), [lists](https://support.google.com/docs/answer/3300615), [tables](https://support.google.com/docs/answer/1696711), [images](https://support.google.com/docs/answer/97447), [drawings](https://support.google.com/docs/answer/179740), [charts](https://support.google.com/docs/answer/7009814), [equations](https://support.google.com/docs/answer/160749), [symbols](https://support.google.com/docs/answer/3371015)
- Pages: [pages or pageless](https://support.google.com/docs/answer/11528737), [page settings](https://support.google.com/docs/answer/10296604), [breaks](https://support.google.com/docs/answer/11526892), [columns](https://support.google.com/docs/answer/7029052), [headers and footnotes](https://support.google.com/docs/answer/86629), [watermarks](https://support.google.com/docs/answer/11560109), [line numbers](https://support.google.com/docs/answer/13820512)
- Structure: [tabs](https://support.google.com/docs/answer/15499791), [outline and rulers](https://support.google.com/docs/answer/6367684), [links and bookmarks](https://support.google.com/docs/answer/45893), [citations](https://support.google.com/docs/answer/10090962), [chips](https://support.google.com/docs/answer/10710316), [variables](https://support.google.com/docs/answer/13584275), [custom blocks](https://support.google.com/docs/answer/13584759)
- Tools: [find and replace](https://support.google.com/docs/answer/62754), [spelling](https://support.google.com/docs/answer/57859), [autocorrect](https://support.google.com/docs/answer/12022089), [word count](https://support.google.com/docs/answer/39003), [translate](https://support.google.com/docs/answer/187189), [compare](https://support.google.com/docs/answer/18512262), [Markdown](https://support.google.com/docs/answer/12014036), [typing suggestions](https://support.google.com/docs/answer/9643962)
- Files and review: [files](https://support.google.com/docs/answer/49114), [export formats](https://developers.google.com/workspace/drive/api/guides/ref-export-formats), [Office files](https://support.google.com/docs/answer/6055139), [printing](https://support.google.com/docs/answer/143346), [comments](https://support.google.com/docs/answer/65129), [suggestions](https://support.google.com/docs/answer/6033474), [version history](https://support.google.com/docs/answer/190843)
- Voice, audio, and access: [voice typing](https://support.google.com/docs/answer/4492226), [Docs Live](https://support.google.com/docs/answer/17256297), [audio](https://support.google.com/docs/answer/16386234), [keyboard shortcuts](https://support.google.com/docs/answer/179738), [screen readers](https://support.google.com/docs/answer/1632201), [Gemini](https://support.google.com/docs/answer/13951448)
- Recent changes: [release notes](https://releasebot.io/updates/google/google-docs), [Wonder Tools' 20 favorite features](https://wondertools.substack.com/p/google-docs-my-20-favorite-features)
