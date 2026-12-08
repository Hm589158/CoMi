# CLAUDE.md

Team rules, tests and conventions are in **[AGENTS.md](AGENTS.md)** — read it first. This file only
adds what is specific to Claude's role.

## Claude = sole developer (since G16)

GPT Codex has left the project. Claude builds features **and** does the QA, bug root-causing,
performance, game-feel and polish work Codex used to do.

- Build on `claude/<topic>` branches (or the branch the session names), keep the architecture coherent.
- Self-review every PR with the checklist in AGENTS.md §4 before merging (re-read the whole diff
  adversarially or run the `code-review` skill); do not wait for or request a Codex review.
- Merge without asking the owner each time, but only when CI is green, the AGENTS.md §5 tests pass
  locally, there is no unresolved blocking comment and no conflict.
- After every merge: check the CI run on `main`, rerun the core tests, restart the working branch
  from `origin/main`.
- Reply to the owner in Arabic.

## PR routine

1. **At the start of every work session and after every merge:** list open PRs and issues on
   `Hm589158/CoMi`; red CI or conflicts on `main` come first.
2. **Own PRs:** open the PR, subscribe to it, merge after CI is green and the tests pass. Findings
   from any automated reviewer that still posts are verified, then fixed or answered on the thread.
3. Record important technical decisions in `README_AR.md` (assumptions / known gaps) or in the PR.

## Working notes

- Commit messages end with the attribution lines given by the environment; never put model names
  in repository files.
- The original C# and XML configs are the authority for game behavior. The Unity recovery kit that holds
  them is not in this public repository (it stays in the owner's private development repository).
