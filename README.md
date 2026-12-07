# stmutate: mutation testing for Stata and Mata commands

A mutant is your command with one small, deliberate bug. If your tests fail,
the mutant is killed; if they still pass, there is a bug your tests cannot
see. stmutate makes the mutants, runs your test do-file against each one in
its own batch Stata, and scores the tests.

| Command | What it does |
|---|---|
| `mutgen` | writes a manifest of mutants for a command's `.ado`/`.mata` files (comparisons, missing values, the estimation sample, sort order, weights, stored results, error checks, Mata matrix code, ...), plus coverage probes |
| `mutrun` | runs the baseline twice, then every mutant in parallel batch Statas with a time limit; kill history, known-equivalent verdicts |
| `mutdata` | runs the command on broken copies of its data (missing and extended missing values, strings, empty data, shuffled rows) and checks its contract |

## Install

```stata
net install stmutate, from("https://raw.githubusercontent.com/szabobarnaKI/stmutate/main/") replace
help stmutate_guide
```

Optional tutorial files (the test file of the toy command `mutdemo`, and a
prompt for an AI reviewer that proposes mutants), copied to the working directory:

```stata
net get stmutate, from("https://raw.githubusercontent.com/szabobarnaKI/stmutate/main/")
```

On Windows, type `discard` (or restart Stata) before reinstalling: Stata keeps
`stmutate.jar` locked once `mutrun` has used it.

## Getting started

`help stmutate_guide` is a step-by-step walkthrough: a 10-minute tutorial on
`mutdemo`, preparing a test file, generating and running mutants, reading the
results, judging survivors (gap, equivalent, tolerated, dead), survivor
reruns, the kill history, light tests, data fuzzing, and a worked example.

## Requirements

Stata 16 or later. Java runs only through `javacall` and `stmutate.jar`
(Java 8 bytecode; source in `jar/MutLaunch.java`). Developed and tested on
Stata 19; Stata 16 support is assumed, not confirmed. Check that your Stata
licence allows several Stata processes at the same time before using
`mutrun, jobs()` above 1.

## Author

Barna Szabó-Söderberg, Karolinska Institutet.

Developed using substantial work from Claude AI (Anthropic), with human
supervision.
