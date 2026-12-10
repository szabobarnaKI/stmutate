{smcl}
{* *! version 0.2.0  07dec2026}{...}
{title:Title}

{phang}
{bf:stmutate_guide} {hline 2} How to do mutation testing of a Stata command, step by step


{title:Contents}

{p2colset 5 10 12 2}{...}
{p2col:1.}{help stmutate_guide##idea:The idea in one minute}{p_end}
{p2col:2.}{help stmutate_guide##try:Try it on the toy command (10 minutes)}{p_end}
{p2col:3.}{help stmutate_guide##testfile:Make your test file ready}{p_end}
{p2col:4.}{help stmutate_guide##generate:Step 1: generate mutants (mutgen)}{p_end}
{p2col:5.}{help stmutate_guide##run:Step 2: run them (mutrun)}{p_end}
{p2col:6.}{help stmutate_guide##read:Step 3: read the results}{p_end}
{p2col:7.}{help stmutate_guide##judge:Step 4: judge each survivor}{p_end}
{p2col:8.}{help stmutate_guide##rerun:Step 5: write the tests, rerun the survivors}{p_end}
{p2col:9.}{help stmutate_guide##history:The kill history and learn()}{p_end}
{p2col:10.}{help stmutate_guide##equiv:Skipping known-equivalent mutants}{p_end}
{p2col:11.}{help stmutate_guide##speed:Making rounds faster: fail-fast and light tests}{p_end}
{p2col:12.}{help stmutate_guide##data:Breaking the data instead: mutdata}{p_end}
{p2col:13.}{help stmutate_guide##example:A worked example: the stcoxem pilot}{p_end}
{p2col:14.}{help stmutate_guide##checklist:Checklist for one round}{p_end}
{p2colreset}{...}


{marker idea}{...}
{title:1. The idea in one minute}

{pstd}
Your tests pass. But would they fail if the code were wrong? Mutation testing answers that question by making the code
wrong on purpose, one small bug at a time, and running the tests against each broken copy.

{phang2}- A {it:mutant} is a copy of your command with one deliberate bug: a {cmd:<} that became {cmd:<=}, a
{cmd:markout} line that was deleted, {cmd:if `touse'} dropped from a {cmd:summarize}, a {cmd:return scalar} line
removed.{p_end}
{phang2}- If at least one test fails, the mutant is {bf:killed}: your tests notice that kind of bug.{p_end}
{phang2}- If every test still passes, the mutant {bf:survived}: there is a bug your tests cannot see. Each survivor
points to a missing test.{p_end}

{pstd}
The {it:mutation score} is killed / (killed + survived). A first round on a mature command often scores 30-60%. That is
normal and is the point: the survivors are a precise to-do list for the test file.

{pstd}
Your source files are never changed. Every mutant lives in a temporary folder and runs in its own batch Stata, which is
closed afterwards.

{pstd}
The three commands:

{p2colset 5 16 18 2}{...}
{p2col:{helpb mutgen}}reads your {cmd:.ado}/{cmd:.mata} files and writes a {it:manifest}: a tab-separated list of
mutants, one per row{p_end}
{p2col:{helpb mutrun}}runs your test do-file against the unmutated code twice (the baseline), then against every
mutant, and scores the tests{p_end}
{p2col:{helpb mutdata}}breaks the {it:data} instead of the code (missing values, strings, empty data, shuffled rows) and
checks that the command behaves{p_end}
{p2colreset}{...}


{marker try}{...}
{title:2. Try it on the toy command (10 minutes)}

{pstd}
The package comes with a toy command, {cmd:mutdemo} (the mean of a variable with a confidence interval), and its test
file. {cmd:net get} copies the test file to the working directory; copy the installed {cmd:mutdemo.ado} there too,
because {cmd:mutgen} mutates files in the working directory:

{phang2}{cmd:. cd "C:/temp/mutdemo"}{p_end}
{phang2}{cmd:. net get stmutate, from("}{it:where you installed stmutate from}{cmd:")}{p_end}
{phang2}{cmd:. findfile mutdemo.ado}{p_end}
{phang2}{cmd:. copy "`r(fn)'" mutdemo.ado, replace}{p_end}
{phang2}{cmd:. do test_mutdemo.do}{space 20}{it:(all 6 tests should pass)}{p_end}
{phang2}{cmd:. mutgen mutdemo.ado, saving(mutdemo_mutants.tsv) replace}{p_end}
{phang2}{cmd:. mutrun using mutdemo_mutants.tsv, test(test_mutdemo.do) replace}{p_end}

{pstd}
{cmd:mutrun} prints one line per mutant, the score, and the ids of the survivors. Open {cmd:mutdemo_mutants.tsv} and
{cmd:mutrun_results.tsv} in a spreadsheet or the Data Editor ({cmd:import delimited ..., delimiter(tab)}) and look at a
survivor: which line did it change, and why did no test notice? Then read on.


{marker testfile}{...}
{title:3. Make your test file ready}

{pstd}
{cmd:mutrun} runs your test do-file as it is, once per mutant. It decides "killed" or "survived" from the do-file's
return code, so the file must {bf:exit with a nonzero code when a test fails}. A few conventions make the results much
more useful:

{phang2}1. Run each test through a helper that collects the failed ids in a global ({cmd:FAILS}) and "id:rc" pairs in
{cmd:MUT_RCS}, and exit 9 at the end if anything failed. {cmd:mutrun} then reports which test killed each mutant, and
whether it was an assertion (rc 9, good) or a crash.{p_end}
{phang2}2. Be deterministic: {cmd:set seed} before anything random. The baseline runs twice and must pass both
times.{p_end}
{phang2}3. Do not depend on the working directory: use {cmd:sysuse}, {cmd:webuse} or data you build in the file; write
temporary files with {cmd:tempfile}.{p_end}
{phang2}4. Never change the adopath in the test file. {cmd:mutrun} puts the mutant first on the adopath; a test file
that does {cmd:adopath ++} {it:your folder} loads the original code and every mutant survives.{p_end}
{phang2}5. When the environment variable {cmd:MUTRUN_ACTIVE} is set, skip uploads ({cmd:ghlog}), notifications and graph
exports; otherwise you get one upload per mutant.{p_end}
{phang2}6. Assert values, not only "it
ran": {cmd:assert reldif(r(mean), 6165.2568) < 1e-8}, {cmd:assert e(N) == 69}, {cmd:rcof "mycmd x in 1" == 2001}. A test
that only checks {cmd:_rc != 0} for errors kills almost nothing ({cmd:mutgen, testlint()} finds those).{p_end}

{pstd}
A minimal helper (the full version is in {cmd:test_mutdemo.do}, see {help stmutate##conventions:stmutate}):

{phang2}{cmd:program define runtest}{p_end}
{phang3}{cmd:gettoken id 0 : 0}{p_end}
{phang3}{cmd:capture noisily `0'}{p_end}
{phang3}{cmd:local rc = _rc}{p_end}
{phang3}{cmd:if `rc' {c -(}}{p_end}
{phang3}{cmd:    global FAILS "$FAILS `id'"}{p_end}
{phang3}{cmd:    global MUT_RCS "$MUT_RCS `id':`rc'"}{p_end}
{phang3}{cmd:{c )-}}{p_end}
{phang2}{cmd:end}{p_end}
{phang2}{cmd:global FAILS ""}{p_end}
{phang2}{cmd:global MUT_RCS ""}{p_end}
{phang2}{cmd:runtest t1 t1}{p_end}
{phang2}{cmd:runtest t2 t2}{p_end}
{phang2}{cmd:exit = ("$FAILS" != "") * 9}{p_end}

{pstd}
Before the first round, write the tests that {cmd:knowledge/test_patterns.md} asks for each feature your code has
(missing values, {cmd:if}/{cmd:in}, weights, {cmd:level()}, every stored result, every error branch). It is cheaper to
write them up front than to find them one survivor at a time.


{marker generate}{...}
{title:4. Step 1: generate mutants (mutgen)}

{phang2}{cmd:. mutgen mycmd.ado mycmd_p.ado, saving(mycmd_mutants.tsv) replace testlint(test_mycmd.do)}{p_end}

{pstd}
{cmd:mutgen} knows the bugs that are typical of ado and Mata code: comparisons (REL), logic (LOG, NEG), arithmetic and
constants (ARI, CON), missing values (MIS, XMS), the estimation sample (SMP), sort order and {cmd:_n} (SRT), weights
(WGT), macro evaluation (MAC), option defaults (OPT), stored results (RET), error checks (ERR), deleted lines (DEL) and
Mata matrix operators (MAT). It samples at most {cmd:max()} of them (150 by default) and adds {it:coverage probes}
(COV): an {cmd:exit 9999} at the start of each block, which tells you whether any test reaches that block at all.

{pstd}
Each manifest row is one mutant: {it:id file line col len op orig repl status note}. You can edit the file by hand:

{phang2}- {bf:status} empty = run it; {cmd:equivalent}, {cmd:tolerated}, {cmd:dead}, {cmd:skip} = do not run
it; {cmd:gap} = a known gap, still run.{p_end}
{phang2}- {bf:Hand-written mutants}: rows with ids 1000 and up and op {cmd:AI-}{it:kind}. Use {cmd:col} {cmd:find} to
replace the first match of {it:orig} on the line. The file {cmd:mutant_prompt.md} is a prompt for a fresh AI assistant
that reads the help file, the code and the tests and proposes 20-40 plausible bugs as manifest rows. These "reviewer"
mutants find a different kind of gap (a wrong branch, an option dropped on the way to an inner command, groups matched
by position) and were the most productive kind in the stcoxem pilot.{p_end}
{phang2}- Rerunning {cmd:mutgen ..., replace} keeps the statuses, notes and AI rows of the old manifest.{p_end}

{pstd}
If your command calls a helper ado of your own in another folder, list it too (with its full path) and give its folder
to {cmd:mutrun} in {cmd:dirs()}.


{marker run}{...}
{title:5. Step 2: run them (mutrun)}

{phang2}{cmd:. mutrun using mycmd_mutants.tsv, test(test_mycmd.do) replace}{p_end}

{pstd}
What happens:

{phang2}1. The {bf:baseline}: the test file runs twice on the unmutated code, each time in a fresh batch Stata. Both
runs must pass. If not, {cmd:mutrun} stops and shows the end of the batch log: fix the test file first. The slower run
sets the time limit per mutant ({cmd:timeout()} times it, at least {cmd:mintimeout()} seconds).{p_end}
{phang2}2. Each mutant is applied to a temporary copy and run in its own batch Stata. Several run at the same
time: {cmd:jobs(auto)} starts with about a third of your processors and backs off when your other programs need the
CPU. Check that your Stata licence allows several Stata processes.{p_end}
{phang2}3. One result row per mutant goes to {cmd:mutrun_results.tsv} (and, while running, to
{cmd:mutrun_results_partial.tsv}, so a run stopped with Break is not lost).{p_end}
{phang2}4. At the end, or after an error or Break, the batch Statas are stopped, the temporary folder is deleted, and
every adopath entry that was added is removed again. {cmd:r(adopath_ok)} confirms it.{p_end}

{pstd}
A first round of 150 mutants against a test file that takes one minute takes roughly 150 x 1 min / jobs. Survivors are
the expensive part: they run the whole suite. See {help stmutate_guide##speed:section 11} for how to cut that.


{marker read}{...}
{title:6. Step 3: read the results}

{pstd}
Every mutant gets one of these results:

{p2colset 5 22 24 2}{...}
{p2col:{cmd:killed-assert}}a test failed an {cmd:assert} (rc 9): the best kind of kill{p_end}
{p2col:{cmd:killed-error}}a test stopped with another error; a kill, but a weak one: the bug crashed something rather
than giving a wrong answer that a test caught{p_end}
{p2col:{cmd:killed-timeout}}it ran too long, also when run again alone (often an endless loop); counted as killed, but
check it{p_end}
{p2col:{cmd:survived}}every test passed: look at it (step 4){p_end}
{p2col:{cmd:stillborn}}the mutated file does not even load; not counted{p_end}
{p2col:{cmd:badpatch}}the manifest no longer matches the source (you edited the code): run {cmd:mutgen ..., replace}
again{p_end}
{p2col:{cmd:reached}/{cmd:unreached}}coverage probes: an {cmd:unreached} block is code no test runs; every mutant in it
survives{p_end}
{p2colreset}{...}

{pstd}
Read in this order: (1) {cmd:r(adopath_ok)} and the baseline; (2) the {bf:unreached} probes, because one missing test
there explains many survivors at once; (3) the survivors, grouped by program and operator; (4) the {it:assertion share}
({cmd:r(assert_share)}): if most kills are {cmd:killed-error}, your tests catch crashes but rarely check values.


{marker judge}{...}
{title:7. Step 4: judge each survivor}

{pstd}
Open the source at the survivor's line and
ask: {it:is there any input, allowed by the help file, for which the mutated code gives a different result?} Then give
it one of four verdicts:

{p2colset 5 20 22 2}{...}
{p2col:{bf:gap}}Yes, there is such an input, and no test uses it. {bf:Write a test.} Most survivors are gaps.{p_end}
{p2col:{bf:equivalent}}No input can tell the two versions apart. Set status {cmd:equivalent} and say why in the note. Do
not write a test.{p_end}
{p2col:{bf:tolerated}}The results differ, but only in a way the help file does not promise (spacing of the output, the
number of iterations, speed). Set status {cmd:tolerated}.{p_end}
{p2col:{bf:dead}}The code can never run (a message printed inside {cmd:quietly} by every caller). Set status
{cmd:dead}; the dead code itself goes on the command's revision list.{p_end}
{p2colreset}{...}

{pstd}
Typical equivalent mutants seen so far:

{phang2}- {cmd:x < .} changed to {cmd:x != .} inside a Mata function that reads nothing from Stata: Mata's own numbers
never hold {cmd:.a}-{cmd:.z}.{p_end}
{phang2}- {cmd:if `touse'} removed from {cmd:generate `tmp' = ...} when {cmd:`tmp'} is only ever read with
{cmd:if `touse'}.{p_end}
{phang2}- {cmd:local x = expr} changed to {cmd:local x expr} when {cmd:`x'} is only used where Stata evaluates it anyway
({cmd:if `x'}, {cmd:display %9.0g `x'}).{p_end}
{phang2}- {cmd:capture} removed from {cmd:matrix A = e(x)}: Stata does not fail when {cmd:e(x)} is absent.{p_end}

{pstd}
{bf:The survivor rule}: a surviving mutant gets a {bf:new test}, not a code change. The code is only changed when the
new test shows that the current code breaks its own help file; then it is a bug, found by mutation testing, and goes on
the command's revision list.

{pstd}
Be suspicious of "equivalent". If you can only show it by reading the code, say so in the note. If you are not
sure, write a small diagnostic do-file that runs the original and the mutated line on tricky input and prints both. In
the stcoxem pilot, several survivors first judged equivalent turned out to be real gaps once tested on an interaction
without its main effects.


{marker rerun}{...}
{title:8. Step 5: write the tests, rerun the survivors}

{pstd}
For each gap, write the test that would kill it. Good tests for survivors follow
{cmd:knowledge/test_patterns.md}: compare with an independent implementation or a known answer, use data that hits the
boundary exactly, use group codes that are not 1, 2, 3, compare the whole matrix and its stripe, not one element.

{pstd}
{bf:Run every new test on the original code first}, on its own. A new test that fails on correct code makes the baseline
fail and stops the whole next round. Uncertain checks go into a separate diagnostic do-file until they pass.

{pstd}
Then rerun only the survivors, without a new baseline:

{phang2}{cmd:. mutrun using mycmd_mutants.tsv, test(test_mycmd.do) survivors(mutrun_results.tsv) nobaseline saving(rerun1.tsv) replace}{p_end}

{pstd}
Repeat until every survivor is killed or has a verdict. Two or three rounds are typical. Then commit the manifest with
its statuses, so later rounds keep the same ids and your verdicts. Once the rounds settle, also copy the new tests into
the command's certification script, one check per weakness.


{marker history}{...}
{title:9. The kill history and learn()}

{pstd}
With {cmd:history(}{it:file}{cmd:)}, {cmd:mutrun} remembers which test killed which mutant, keyed by the file, the
program or Mata function, the operator and the original and replacement text. The key still matches after {cmd:mutgen}
renumbers the mutants or lines move.

{phang2}{cmd:. mutrun using mycmd_mutants.tsv, test(test_mycmd.do) history(mycmd_killhist.tsv) replace}{p_end}

{pstd}
What it gives you:

{phang2}1. {bf:The likely killer runs first.} Before each mutant runs, {cmd:mutrun} sets the global {cmd:MUT_ORDER} to
the tests most likely to kill it (the tests that killed the same mutant before, then those that killed nearby
mutants, then the best kills-per-second). Your test file moves them to the front:{p_end}

{phang3}{cmd:local tl t1 t2 t3 t4 t5 t6}{p_end}
{phang3}{cmd:local mo $MUT_ORDER}{p_end}
{phang3}{cmd:local mo : list mo & tl}{p_end}
{phang3}{cmd:local tl : list tl - mo}{p_end}
{phang3}{cmd:local tl `mo' `tl'}{p_end}
{phang3}{cmd:foreach k of local tl {c -(}}{p_end}
{phang3}{cmd:    runtest `k' `k'}{p_end}
{phang3}{cmd:{c )-}}{p_end}

{pmore}
With fail-fast ({help stmutate_guide##speed:section 11}) a known mutant is then killed in seconds. The verdict never
changes: a mutant that passes the first tests still runs the rest.{p_end}

{phang2}2. {bf:Slow mutants start first.} Mutants with no known killer (likely survivors, which run the whole suite) are
queued first and quick kills last, so no processor sits idle at the end.{p_end}
{phang2}3. {bf:Your verdicts are remembered.} A row you marked {cmd:equivalent} or {cmd:tolerated} is stored as a
verdict (key plus the text of the source line). In a later manifest, the same mutant on the same line is not run
again, even with a new id. If a mutant with a verdict is ever killed, the verdict is dropped.{p_end}

{pstd}
{cmd:learn(}{it:file}{cmd:)} fills a history without running anything: from an earlier results file (kills) or from a
manifest with statuses (verdicts). Rows whose original text is no longer on their line (an older version of the code)
are skipped.

{phang2}{cmd:. mutrun using mycmd_mutants.tsv, test(test_mycmd.do) history(mycmd_killhist.tsv) learn(rerun1.tsv)}{p_end}
{phang2}{cmd:. mutrun using mycmd_mutants.tsv, test(test_mycmd.do) history(mycmd_killhist.tsv) learn(mycmd_mutants.tsv)}{p_end}

{pstd}
For the test times used in the ordering, let your {cmd:runtest} helper append "{it:id}:{it:seconds}" to the global
{cmd:MUT_TIMES} (see {cmd:test_mutdemo.do}). Keep the history file outside the folder that you overwrite from GitHub.


{marker equiv}{...}
{title:10. Skipping known-equivalent mutants}

{pstd}
In a first round, survivors cost most of the time (in the stcoxem pilot, 92% of the CPU time), and a third of them were
equivalent. Two things avoid running those again:

{phang2}- {bf:Rules in mutgen.} Mutants that match a known-equivalent pattern are not sampled. They are written at the
end of the manifest with status {cmd:equivalent} (or {cmd:tolerated}) and a note {cmd:rule }{it:TAG}, so you can see
them and run one by clearing its status. The rules are XMSMATA (extended missing values in a Mata function that reads no
Stata data), SMPTEMP (a tempvar made and read only with {cmd:if `touse'}) and DISP (spacing in a {cmd:display}
directive). {cmd:noequiv} turns them off. See {help mutgen##equivrules:mutgen}.{p_end}
{phang2}- {bf:Verdicts in the kill history.} Everything you judged by hand
({help stmutate_guide##history:section 9}).{p_end}

{pstd}
The rules are deliberately narrow: measured on the stcoxem rounds, they matched 13 hand-marked survivors and no killed
mutant. A broader pattern ("MAC is usually equivalent") is not a rule; judge those one by one.


{marker speed}{...}
{title:11. Making rounds faster: fail-fast and light tests}

{pstd}
A killed mutant needs only one failing test; a survivor needs all of them. So:

{phang2}1. {bf:Fail-fast under mutrun.} When {cmd:MUTRUN_ACTIVE} is set, stop after the first failed test: the mutant is
already killed.{p_end}
{phang2}2. {bf:Cheap and broad tests first.} A test that checks many stored results on a small model kills more per
second than a slow simulation.{p_end}
{phang2}3. {bf:Light tests.} A slow test whose time depends on the data size can run on smaller data under {cmd:mutrun}
(e.g. 80 groups instead of 250), and at full size in your normal test run. Read {cmd:MUTRUN_ACTIVE} (or your own switch)
in the test file to choose the size. {bf:Verify a light test}: rerun the mutants the full test killed (with
{cmd:only()}) and check that the light version still kills them. A test whose time is not driven by the data size gains
nothing; keep it full. In the stcoxem pilot, three light tests cut about 85 seconds from each survivor run.{p_end}
{phang2}4. {bf:Fewer tests in survivor reruns.} {cmd:tier(}{it:name}{cmd:)} is passed to the test file as
{cmd:MUTRUN_TIER}. A survivor has already passed every old test against the same code, so a rerun can run only the new
or changed tests ({cmd:tier(changed)}, read by your test file).{p_end}
{phang2}5. {bf:Repeated fits.} If many tests fit the same model on the same data, a small cache that restores stored
estimates on an exact repeat saves time under {cmd:mutrun} (see {cmd:knowledge/test_patterns.md}).{p_end}
{phang2}6. {bf:Leave out known endless loops.} A mutant that times out after 25 minutes every time can be given status
{cmd:skip} with a note.{p_end}


{marker data}{...}
{title:12. Breaking the data instead: mutdata}

{pstd}
A check that was never written cannot be mutated away, so code mutation cannot find it. {cmd:mutdata} looks for
those: it runs your command on the intact data, then on broken copies, and checks a {it:contract} for each.

{phang2}{cmd:. sysuse auto, clear}{p_end}
{phang2}{cmd:. mutdata, cmd(mycmd price mpg weight)}{p_end}

{p2colset 5 12 14 2}{...}
{p2col:DMIS}one value set to {cmd:.}: same result as dropping that row, or a clean error{p_end}
{p2col:DXMS}one value set to {cmd:.a}: the same (extended missing is missing too){p_end}
{p2col:DALM}a variable all missing: behaves like no observations{p_end}
{p2col:DSTR}a variable turned into a string: the command must refuse it{p_end}
{p2col:DSHF}rows shuffled: the same result{p_end}
{p2col:DCON, DBIG, DEMP, DONE}constant variable, a huge value, no observations, one observation: shown for you to
judge{p_end}
{p2colreset}{...}

{pstd}
{bf:FLAG} is a likely bug or a missing check; {bf:rejected} means the command refuses data it could handle (worth a
look); a Mata run-time error (r(3000)-r(3999)) is always flagged, because the user should get a clear message. Put
{cmd:mutdata ...} followed by {cmd:assert r(flagged) == 0} into your test file once the flags are resolved. Run
{cmd:mutdata} interactively; it does not start batch Statas.


{marker example}{...}
{title:13. A worked example: the stcoxem pilot}

{pstd}
{cmd:stcoxem} (a Cox model with a frailty, fitted by EM) was the first command tested this way, in December 2026. It
already had a full certification script.

{phang2}- {bf:Round 1}: 182 mutants (150 generated, 32 written by an AI reviewer). Score 35%: 118 survived. Many in the
output code ({cmd:level()} never checked in the coefficient table), stored results never asserted, and the EM
accelerator (bugs that only change speed).{p_end}
{phang2}- {bf:Judging}: 37 of the 118 were equivalent or tolerated (XMS inside Mata, {cmd:if `touse'} on
tempvars, display spacing). These became the mutgen rules of {help stmutate_guide##equiv:section 10}.{p_end}
{phang2}- {bf:Rounds 2-4}: new tests for each gap, run on the original code first, then survivor reruns. One reviewer
mutant led to a real bug: with an interaction that has no main effects ({cmd:c.x1#i.x3}), stcoxem fixed a coefficient at
zero that {cmd:stcox} estimates. That went on the revision list and was fixed in the next version.{p_end}
{phang2}- {bf:Release}: 138 of 138 mutants killed, no open survivors; the new tests went into the certification
script.{p_end}
{phang2}- {bf:Speed}: target tests first (later the kill history), fail-fast, light versions of the three slowest
tests, and a fit cache brought killed mutants down to 6-40 seconds; survivors still ran the full suite (about 3
minutes).{p_end}


{marker checklist}{...}
{title:14. Checklist for one round}

{phang2}1. Tests pass on the original code; {cmd:MUTRUN_ACTIVE} skips uploads; failed ids go to {cmd:$FAILS}.{p_end}
{phang2}2. {cmd:mutgen} {it:files}{cmd:, saving(}{it:manifest}{cmd:) replace testlint(}{it:testfile}{cmd:)}; add AI
reviewer rows if you like.{p_end}
{phang2}3. {cmd:mutrun using} {it:manifest}{cmd:, test(}{it:testfile}{cmd:) history(}{it:killhist}{cmd:) replace}{p_end}
{phang2}4. Check {cmd:r(adopath_ok)}, then unreached probes, then survivors.{p_end}
{phang2}5. Each survivor: gap (new test), equivalent, tolerated or dead (status + note in the manifest).{p_end}
{phang2}6. New tests pass on the original code, alone and in the suite.{p_end}
{phang2}7. {cmd:mutrun ..., survivors(}{it:results}{cmd:) nobaseline saving(}{it:rerun}{cmd:)}; repeat 5-7.{p_end}
{phang2}8. Commit the manifest with statuses and the history; copy the new tests into the certification script; note
real bugs on the revision list.{p_end}


{title:Also see}

{psee}
{helpb stmutate}, {helpb mutgen}, {helpb mutrun}, {helpb mutdata}
{p_end}
