# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

## Proof of concept

The project is in proof-of-concept mode: everything is developed directly on `main`. Commit on `main` without creating a branch or opening a pull request.

## Development workflow

1. We implement a dummy version of the interface, without a backend, golden tests, or any other tests. No interface validation is performed at this stage.

2. We implement the backend functionality and integrate it with the interface, without writing any golden tests or other tests. Neither the interface nor the implementation logic is validated at this stage.

3. We validate the interface and the implementation logic, and write both frontend and backend tests.


## Coding conventions

- **All comments in English**, in every language of the codebase (existing French comments are legacy to be translated, not imitated).
- **Prefer long, descriptive names over explanatory comments.** Make the code's intent clear through naming, even when that requires longer names. Never add a comment that merely restates the code. Comments should explain only what the code cannot express: a reason, an external rule, a trap, or a sign or unit convention. Do not document a member whose name already makes its purpose clear.
- **No manual line breaks in Markdown files.** Every paragraph and every list item is written on a single line, however long, in every `.md` file of the repository.

## Commit messages and pull requests

Commit messages, and the titles and descriptions of pull requests, are written in English.

## Branch names

Outside proof-of-concept mode, branch names must start with `fix/` (**bug fixes**), `feature/` (**new features**) or `ci/` (**CI and runner work**).

## Pull requests

Outside proof-of-concept mode, pull requests must be opened as drafts.

## Ask when in doubt

When needed, or when the instructions are unclear, never hesitate to ask the user for clarification or more information.
