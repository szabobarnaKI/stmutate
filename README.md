# stmutate

Mutation testing for Stata and Mata commands.

| Command | What it does |
|---|---|
| `mutgen` | writes a manifest of mutants (one deliberate bug each) for a command's `.ado`/`.mata` files, plus coverage probes; on request (`lint16`, `lintonly`) lints for features newer than Stata 16, and for weak error tests |
| `mutrun` | runs the baseline twice and then every mutant in its own batch Stata (parallel, with a time limit), scores the tests, writes a results file |
| `mutdata` | runs the command on broken copies of its test data (one `.` or `.a`, an all-missing or string variable, 0 or 1 observations, a constant or huge value, shuffled rows) and checks the contract: same result as dropping the rows, a clean error, or the same result in any row order |

Requires Stata 16 or later. Java runs only through `javacall` and
`stmutate.jar` (Java 8 bytecode), so the same code path runs on Stata 16 to
19. Stata 16 support is assumed, not confirmed; reports from Stata 16 users are welcome.

## Install

```stata
net install stmutate, from("https://raw.githubusercontent.com/szabobarnaKI/stmutate/main/") replace
net get stmutate, from("https://raw.githubusercontent.com/szabobarnaKI/stmutate/main/")   // optional: tutorial files
help stmutate_guide
```

`help stmutate_guide` is the walkthrough of mutation testing. `net get` copies the tutorial files
(`mutdemo.ado`, `test_mutdemo.do`, `mutant_prompt.md`) to the current folder.

## One round

```stata
* run_mycmd_mut.do
cd "C:/work/mycmd"                       // folder with mycmd.ado and test_mycmd.do
log using mycmd_mut.log, text replace name(mlog)
mutgen mycmd*.ado, saving(mycmd_mutants.tsv) replace testlint(test_mycmd.do)
mutrun using mycmd_mutants.tsv, test(test_mycmd.do) jobs(4) replace
log close mlog
```

Then classify each survivor (test gap, equivalent, dead code, tolerated), write the
missing tests, set the status of equivalent mutants in the manifest, and rerun only
the survivors:

```stata
mutrun using mycmd_mutants.tsv, test(test_mycmd.do) survivors(mutrun_results.tsv) nobaseline saving(rerun.tsv) replace
```

Hand-written mutants: `mutant_prompt.md` is a prompt for a fresh AI reviewer
that proposes plausible bugs against the help file, as manifest rows with ids
1000 and up. `mutgen ..., replace` keeps them.

## Files

- `mutgen.ado`, `mutrun.ado`, `mutdata.ado`, help files, `stmutate.sthlp`, `stmutate_guide.sthlp` (walkthrough)
- `mutrun_wrap.do`: what each batch Stata runs
- `stmutate.jar`, source `jar/MutLaunch.java`
- `mutdemo.ado` (toy command), `test_mutdemo.do`, `mutant_prompt.md`: tutorial files, via `net get`

## AI disclosure

Developed using substantial work from Claude AI (Anthropic), with human supervision.

## Workflow rules

- A surviving mutant gets a new test, not a code change, unless a test shows
  that the code breaks its help file.
- Weaknesses found go to `ado/<cmd>/revision_backlog.md`, processed when the
  command is revised.
- After a series of mutation rounds, the new tests also go into the
  command's cscript certification script (`<cmd>_cert.do`), one check per
  weakness (Barna, 2026-12-07).
- A command that calls another of your ados (docx -> docxlabel): list both
  files in mutgen (`mutgen docx.ado "C:/.../docxlabel/docxlabel.ado", ...`)
  to mutate both; each mutant changes one file. If the helper lives in
  another folder, give it to mutrun in `dirs()`, so the batch Statas load the
  development copy, not an installed one. If the helper is a documented
  command of its own, also mutation-test it against its own test file.
