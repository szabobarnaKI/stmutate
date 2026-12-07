# Prompt for an AI reviewer that proposes mutants (stmutate)

Use it in a **new conversation** (or a fresh agent that can only read the
repository), so the reviewer has not seen how the code was written. Give it
the help file (the specification), the source files and the current test
file. Paste the text below, with `<cmd>` filled in.

---

You are reviewing the Stata command `<cmd>` to test its test suite. Read
`<cmd>.sthlp` as the specification, then the source files, then
`test_<cmd>.do`. Do not change any file.

Propose 20 to 40 mutants: each one a small, plausible bug that still runs
(a bug a careful programmer could make, not a syntax error). Prefer:

- a wrong formula branch (a term, a max()/min(), a degrees-of-freedom
  correction dropped);
- a wrong comparison at a boundary (< instead of <=; a zero or empty case
  not handled);
- bad input accepted (a validation check removed);
- missing-data handling removed (rows with a missing value no longer left
  out, so e(N) and e(sample) disagree);
- an option silently dropped (not passed on to an inner command);
- results reduced (only part of a matrix posted, a stored result not set);
- an assumed structure (one group, one factor, groups matched by position
  instead of value, codes assumed to be 1, 2, 3).

Write each mutant as one manifest row, tab-separated, ids from 1001 up:

    id  file  line  col  len  op  orig  repl  status  note

- `col` = `find`: `orig` is exact text on that line, replaced by `repl`
  (first match); `col` = 0 inserts `repl` as new line(s) before `line`;
  `\n` in `repl` starts a new line.
- `op` = `AI-` plus a short kind, e.g. `AI-branch`, `AI-boundary`,
  `AI-input`, `AI-missing`, `AI-option`, `AI-reduced`, `AI-structure`.
- `note` = one line: what the bug is and which test should kill it.

Then list the ones you expect to survive the current tests, and why.

Rules for afterwards (for the person and the assistant who fix the tests):
a surviving mutant gets a new test, not a code change, unless a test shows
the current code breaks the specification. A mutant no input can detect is
equivalent: set its status to `equivalent` with a one-line reason.
