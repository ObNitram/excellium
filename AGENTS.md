# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

## Development workflow

1. We implement a dummy version of the interface, without backend, goldens or tests, until the user asks for them.
2. We implement the backend functionality and we link it to the interface, without goldens or tests, until the user asks for them.
3. We implement the tests for the frontend and backend.
4. We implement the goldens for the frontend.
5. We update the changelog.

## Coding conventions

- **All comments in English**, in every language of the codebase (existing French comments are legacy to be translated, not imitated).
- **Prefer long, descriptive names over explanatory comments.** Make the code's intent clear through naming, even when that requires longer names. Never add a comment that merely restates the code. Comments should explain only what the code cannot express: a reason, an external rule, a trap, or a sign or unit convention. Do not document a member whose name already makes its purpose clear.
- **No manual line breaks in Markdown files.** Every paragraph and every list item is written on a single line, however long, in every `.md` file of the repository.

## Branch names

Branch names must start with `fix/` (**bug fixes**), `feature/` (**new features**) or `ci/` (**CI and runner work**).

## Pull requests

Pull requests must be opened as drafts.

## Ask when in doubt

When needed, or when the instructions are unclear, never hesitate to ask the user for clarification or more information.
