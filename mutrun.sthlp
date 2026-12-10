{smcl}
{* *! version 0.1.12  10dec2026}{...}
{title:Title}

{phang}
{bf:mutrun} {hline 2} Run the mutants of a manifest against a test file and score the tests


{title:Syntax}

{p 8 16 2}
{cmd:mutrun using} {it:manifest}{cmd:,} {opt test(dofile)} [{it:options}]

{synoptset 24 tabbed}{...}
{synopthdr}
{synoptline}
{synopt:{opt test(dofile)}}the test file; relative to {cmd:dir()}{p_end}
{synopt:{opt dirs(folders)}}more source folders (e.g. helper ados the command calls, kept elsewhere): put on the batch Statas' adopath after {opt dir()}, removed again afterwards{p_end}
{synopt:{opt dir(folder)}}folder of the command's source files; default the working directory{p_end}
{synopt:{opt jobs(#|auto)}}mutants run at the same time; default {cmd:auto}: start with about a third of the logical processors (1 to 4), then adapt to the CPU load (see below); a number fixes it{p_end}
{synopt:{opt maxj:obs(#)}}upper limit for {cmd:jobs(auto)}; default the start value (more jobs did not run faster on a 15 W laptop){p_end}
{synopt:{opt win:dow(#)}}minimum seconds between two changes of the job count under {cmd:jobs(auto)}; default 20 (at least 10){p_end}
{synopt:{opt time:out(#)}}time limit per mutant as a multiple of the slowest baseline run; default 3. The baseline runs 2 at a time; when more mutants run at once, the limit grows in proportion (jobs/2){p_end}
{synopt:{opt mint:imeout(#)}}lower bound of the time limit, seconds; default 60{p_end}
{synopt:{opt baset:imeout(#)}}time limit of the baseline runs, seconds; default 3600{p_end}
{synopt:{opt nobase:line}}skip the baseline; the time limit is then {cmd:mintimeout()}{p_end}
{synopt:{opt only(numlist)}}run only these manifest ids{p_end}
{synopt:{opt surv:ivors(file)}}run only the mutants that survived or timed out (and probes that were not reached) in an earlier results file{p_end}
{synopt:{opt sav:ing(file)}}results file (tab-separated); default {cmd:mutrun_results.tsv} in {cmd:dir()}{p_end}
{synopt:{opt replace}}replace the results file{p_end}
{synopt:{opt stata(path)}}Stata executable for the batch runs; default: the one running now{p_end}
{synopt:{opt tier(name)}}passed to the tests as {cmd:MUTRUN_TIER}; default {cmd:quick}{p_end}
{synopt:{opt fail:global(name)}}global holding the failed test ids; default {cmd:FAILS}{p_end}
{synopt:{opt mlib(name)}}rebuild Mata library l{it:name}.mlib from {cmd:matafiles()} in each run (experimental){p_end}
{synopt:{opt mata:files(list)}}the .mata files of that library, relative to {cmd:dir()}{p_end}
{synopt:{opt proc:essors(#)}}cores per batch Stata (Stata/MP); default 1, so {opt jobs(#)} Statas use # cores; 0 keeps Stata's default{p_end}
{synopt:{opt cpu:log(file|none)}}CPU log (tab-separated): one row per job 1 to 1.5 seconds after its start, and one per change of the job count; default {it:results}{cmd:_cpu.tsv} next to the results file; {cmd:none} = off; see {it:CPU log}{p_end}
{synopt:{opt poll(#)}}milliseconds between checks on running jobs; default 500{p_end}
{synopt:{opt nohide}}Windows: show the taskbar icon of the batch Statas. By default they start with the {cmd:/i} switch, which hides it; if a Stata does not accept {cmd:/i}, {cmd:mutrun} continues without it{p_end}
{synopt:{opt keep}}keep the temporary folder (for diagnosis){p_end}
{synopt:{opt hist:ory(file)}}kill history (relative to {cmd:dir()}): each mutant runs first the tests that killed it or similar mutants before; updated after the run; see {it:Kill history}{p_end}
{synopt:{opt learn(file)}}with {opt history()}: only add the kills of an earlier results file to the history, run nothing{p_end}
{synoptline}


{title:Description}

{pstd}
{cmd:mutrun} runs the test file against the unmutated code twice, each time
in a fresh batch Stata (the {it:baseline}). Both runs must pass; otherwise
the tests or the environment must be fixed first, and the end of the batch
log is shown. The slowest baseline run sets the time limit per mutant.

{pstd}
Then every mutant is applied to a temporary copy of its source file and run
in its own batch Stata ({cmd:StataMP-64.exe /e do} on Windows, {cmd:-b do}
elsewhere), started from Java ({cmd:stmutate.jar} through {cmd:javacall}).
The batch run puts the mutant's folder first on the adopath and {cmd:dir()}
second, checks that the mutated file loads, runs the test file, removes both
folders from the adopath again, and writes its result.

{pstd}
Results per mutant: {cmd:killed-assert} (a test failed with rc 9),
{cmd:killed-error} (a test failed with another return code),
{cmd:killed-unknown} (failed tests but no return codes in {cmd:$MUT_RCS}),
{cmd:killed-timeout} (ran longer than the time limit, also when run alone), {cmd:survived},
{cmd:stillborn} (does not load),
{cmd:badpatch} (the manifest no longer matches the source: rerun
{cmd:mutgen}), {cmd:noresult} (Stata did not start or did not finish). Coverage
probes are {cmd:reached} or {cmd:unreached}.

{pstd}
Mutation score = killed / (killed + survived), without coverage probes,
stillborn and not-applied mutants. Assertion share = killed-assert / killed.

{pstd}
A mutant that runs longer than the time limit is not counted as killed at once: when other programs use the
computer, a harmless mutant can be too slow. Each such mutant is run once more at the end, alone (one batch Stata),
with the same limit. If it again runs too long it stays {cmd:killed-timeout}; otherwise the result of the second
run counts (killed, or survived). {cmd:r(timeout_rerun)} and {cmd:r(timeout_unconfirmed)} give the numbers.

{pstd}
Break, or an error, stops the running batch Statas, deletes the temporary
folder (unless {opt keep}) and removes any folder that was added to the
adopath during the run.

{pstd}
With {cmd:jobs(auto)}, mutrun watches the CPU load while the mutants run:
at each finished mutant it takes the load of the whole computer, smoothed
over about 15 seconds, minus the share of its own batch Statas. That is the
load of your other programs. Above 40% on two decisions in a row (since 0.1.9;
before, 25%) it stops one batch Stata from being
restarted (at least 1 stays; 2 on 8+ logical processors), so editors and streaming stay responsive;
it adds one back when the expected total load stays at or below 85% (since 0.1.10): the load of other
programs plus (jobs + 1) times the smoothed CPU share of one batch Stata, and the other programs are
below 35%. The cap is {opt maxjobs()} (default: the number of logical processors, so the start value can be exceeded;
before 0.1.10 the default cap was the start value). The number changes at most once per {opt window()} seconds (default
20). The log shows each change, and a table at the end gives the rate at
each jobs level. Without a CPU-load reading (some Java versions) the number
stays at its start value. Since 0.1.7 the share of the batch Statas is
smoothed the same way as the load (before, the load of a job that had just
ended still counted as other programs). Since 0.1.8 the batch share is
measured per process where Java 9 or later reports process CPU time (Stata
17 and later); on Java 8 (Stata 16) the estimate is used.
Since 0.1.9 mutrun's own Stata counts as yours, not as other programs. 0.1.11: the expected load uses the highest
other-programs load and per-job share seen since the last decision (the smoothed values lag behind a rising load).

{pstd}
{it:Why 85%, and how many jobs.} On a 15 W laptop with 12 logical processors (stpaf survivors, 10 Dec 2026) 1, 2, 3, 4,
5, 6 and 8 jobs gave 1.5, 3.1, 3.9, 4.9, 5.4, 6.1 and 7.0 mutants per minute at 16%, 28%, 38%, 47%, 54%, 67% and 84%
system load, with the time per mutant rising from 40 s to 62 s. About 20% of the load comes from processes that cannot
be read (system and security services) and is present with no job running.

{pstd}
{it:CPU log} (0.1.7). Columns: {cmd:event} ({cmd:start} = a job about 1 s
after its start, {cmd:jobs} = a change of the job count), {cmd:job},
{cmd:what} (operator file:line, or the change), {cmd:t} (seconds since the
first check), {cmd:age} (seconds since that job started), {cmd:jobs}
(target), {cmd:nrun} (batch Statas running), {cmd:cpu} (system load 0-1 at
that check, all programs; -1 = not reported), {cmd:cpu_smooth},
{cmd:batch} (share of the logical processors used by the batch Statas),
{cmd:batch_smooth}, {cmd:other} (cpu_smooth - batch_smooth: what
{cmd:jobs(auto)} acts on), {cmd:src} (0.1.8: {cmd:meas} = {cmd:batch} is the
measured CPU time of the batch Statas' processes since the previous check;
{cmd:est} = estimated as nrun x processors / logical processors). 0.1.10: {cmd:expected} (before
{cmd:src}) = expected total load with one more job. 0.1.9: last column {cmd:top_other_procs} = the three busiest
processes outside the batch ({it:name}={it:share of all logical processors}), refreshed about every 5 s.
Also (0.1.7): {cmd:end} = a job has finished ({cmd:what} = its status,
{cmd:age} = its seconds), and {cmd:tick} = a check every 5 seconds
({cmd:what} = {cmd:queue} {it:n} mutants still waiting, or {cmd:tail} = none
waiting, the last jobs finish); from {cmd:nrun} against {cmd:jobs} the idle
slots can be read.

{pstd}
While the run lasts, each result is also written to
{it:saving}{cmd:_partial.tsv}. If the run is stopped (Break, crash), that
file keeps the finished mutants and can be given to {opt survivors()}; it is
deleted when the run ends normally.

{pstd}
Check that your Stata licence allows several Stata processes at the same
time before using {cmd:jobs()} above 1.


{title:Kill history}

{pstd}
With {opt history(file)}, {cmd:mutrun} remembers which test killed which
mutant. The key is the file name, the program or Mata function the line
sits in, the operator and the original and replacement text, so it still
matches after mutgen renumbers the mutants or lines move. Before the run,
each mutant gets a test order: (1) the tests that killed a mutant with the
same key, most kills first; (2) up to two tests that killed the nearest
mutants in the same file (same program first, then by line distance);
(3) every test that ever killed, by kills per second of test time. The
order is written to the job folder and set as global {cmd:MUT_ORDER}
(test ids, space-separated) before the test file runs. The test file decides
how to use it, usually by running those tests first:

{phang2}{cmd:local mo $MUT_ORDER}{p_end}
{phang2}{cmd:local mo : list mo & tests}{p_end}
{phang2}{cmd:local tests : list tests - mo}{p_end}
{phang2}{cmd:local tests `mo' `tests'}{p_end}

{pstd}
The verdict does not change: a mutant that passes the first tests still runs
the others. Test times come from the baseline runs if the test file puts
them in global {cmd:MUT_TIMES} ({it:id}{cmd::}{it:seconds} ...). After the
run the kills (every test in the {cmd:fails} column) and the times are
added to the file, and {cmd:mutrun} reports how often the first test of the
order was the one that killed. {opt learn()} seeds a history from an
earlier results file; rows whose original text is not on their line in the
current source are skipped (results of an older version).

{pstd}
With a history the queue also runs slow mutants first: mutants without a
known killer (likely survivors, which run the whole suite) start first, the
known quick kills last, so they fill the slots at the end of the run. The
results file stays in manifest order.

{pstd}
{it:Verdicts} (0.1.6). A manifest row that you marked {cmd:equivalent} or
{cmd:tolerated} becomes a verdict row of the history (kind {cmd:verdict}:
the same key plus the text of the source line, spaces collapsed, and your
note). With {opt history()}, {cmd:mutrun} learns the verdicts of the
manifest it runs, and a row with an empty status whose key and line text
match a verdict is not run: it is listed as known equivalent/tolerated, with
the note. So a new sample, or a renumbered manifest, does not run the same
mutant again. Rows that {cmd:mutgen} marked by a rule ({cmd:rule ...} notes)
are not learned; mutgen marks them again. A verdict whose mutant is killed
later (you cleared the status, or ran it with {opt only()}, which ignores
verdicts) is dropped from the history. {opt learn()} with a manifest (status
and note columns, no fails column) adds its verdicts without a run.

{title:Example}

{phang2}{cmd:. mutgen mycmd.ado, saving(mycmd_mutants.tsv) replace}{p_end}
{phang2}{cmd:. mutrun using mycmd_mutants.tsv, test(test_mycmd.do) jobs(4) replace}{p_end}
{phang2}{cmd:. mutrun using mycmd_mutants.tsv, test(test_mycmd.do) history(mycmd_killhist.tsv) replace}{p_end}
{phang2}{cmd:. mutrun using mycmd_mutants.tsv, test(test_mycmd.do) survivors(mutrun_results.tsv) nobaseline saving(rerun.tsv) replace}{p_end}


{title:Stored results}

{p2colset 5 24 26 2}{...}
{p2col:{cmd:r(n)}}mutants run{p_end}
{p2col:{cmd:r(jobs)}}batch Statas at the same time at the end{p_end}
{p2col:{cmd:r(jobs_max)}}highest number used{p_end}
{p2col:{cmd:r(jobs_rates)}}mutants done per minute at each jobs level, e.g. {cmd:4:2.1 5:2.4}{p_end}
{p2col:{cmd:r(score)}}mutation score, percent (timeouts count as killed){p_end}
{p2col:{cmd:r(score_notimeout)}}mutation score without the timed-out mutants (a timeout is not a confirmed kill){p_end}
{p2col:{cmd:r(assert_share)}}percent of kills from a failed assertion{p_end}
{p2col:{cmd:r(killed)}}killed (all kinds){p_end}
{p2col:{cmd:r(killed_assert)}, {cmd:r(killed_error)}, {cmd:r(killed_unknown)}, {cmd:r(killed_timeout)}}by kind; timeouts are the confirmed ones{p_end}
{p2col:{cmd:r(timeout_rerun)}, {cmd:r(timeout_unconfirmed)}}mutants that hit the time limit and were rerun alone; of those, the ones that finished within the limit{p_end}
{p2col:{cmd:r(survived)}}survived{p_end}
{p2col:{cmd:r(stillborn)}, {cmd:r(badpatch)}, {cmd:r(noresult)}}not counted in the score{p_end}
{p2col:{cmd:r(skipped)}}rows not run because of their status{p_end}
{p2col:{cmd:r(cov_reached)}, {cmd:r(cov_unreached)}}coverage probes{p_end}
{p2col:{cmd:r(base_sec)}, {cmd:r(timeout_sec)}}slowest baseline run, time limit per mutant{p_end}
{p2col:{cmd:r(adopath_ok)}}1 if the adopath is the same as at the start{p_end}
{p2col:{cmd:r(hidden)}}1 if the batch Statas ran with their taskbar icon hidden ({cmd:/i}){p_end}
{p2col:{cmd:r(survivors)}, {cmd:r(unreached)}}ids{p_end}
{p2col:{cmd:r(saving)}, {cmd:r(manifest)}, {cmd:r(cpulog)}}files{p_end}
{p2col:{cmd:r(hist_known)}, {cmd:r(hist_similar)}, {cmd:r(hist_rateonly)}}with {opt history()}: mutants whose order came from their own key, from similar mutants, from the kill rate only{p_end}
{p2col:{cmd:r(hist_ordered)}, {cmd:r(hist_hit)}}killed mutants with an order; of those, killed by the first test of the order{p_end}
{p2col:{cmd:r(hist_learned)}, {cmd:r(hist_skipped)}, {cmd:r(hist_rows)}}with {opt learn()}: killed mutants added, skipped, rows in the history{p_end}
{p2col:{cmd:r(hist_verdicts_learned)}}with {opt history()} or {opt learn()}: verdicts learned (new or changed){p_end}
{p2col:{cmd:r(hist_verdict_skipped)}}with {opt history()}: mutants not run because of a verdict; ids in {cmd:r(verdict_ids)}{p_end}
{p2col:{cmd:r(hist_verdicts_dropped)}}with {opt history()}: verdicts dropped because their mutant was killed{p_end}
{p2col:{cmd:r(history)}}the history file{p_end}
{p2colreset}{...}


{title:Also see}

{psee}{help stmutate_guide:stmutate_guide} (how to do mutation testing), {helpb mutgen}, {helpb mutdata}, {helpb stmutate}{p_end}
