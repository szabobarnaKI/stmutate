{smcl}
{* *! version 0.2.0  07dec2026}{...}
{title:Title}

{phang}
{bf:stmutate} {hline 2} Mutation testing for Stata and Mata commands


{title:Commands}

{p2colset 5 18 20 2}{...}
{p2col:{helpb mutgen}}write a mutation manifest for a command's source files; optionally lint them for features newer
than Stata 16{p_end}
{p2col:{helpb mutrun}}run every mutant against a test file, each in its own batch Stata, and score the tests{p_end}
{p2col:{helpb mutdata}}run a command on broken copies of its test data (missing values, strings, empty data, shuffled
rows) and check its contract{p_end}
{p2colreset}{...}

{pstd}
{bf:New to mutation testing?} Start with {help stmutate_guide:the step-by-step guide}: what a mutant is, how to run a
first round, how to read the results, how to judge survivors (gap, equivalent, tolerated, dead), the kill
history, skipping known-equivalent mutants, light tests, data fuzzing with {cmd:mutdata}, and a worked example. It
includes a 10-minute tutorial on a toy command.


{title:Installation}

{pstd}
From a folder that holds the package files ({cmd:stata.toc}, {cmd:stmutate.pkg} and the files they list):

{phang2}{cmd:. net install stmutate, from("}{it:folder or URL}{cmd:") replace}{p_end}
{phang2}{cmd:. net get stmutate, from("}{it:folder or URL}{cmd:")}{space 6}{it:(optional: the tutorial test file test_mutdemo.do and the AI reviewer prompt, to the working directory)}{p_end}

{pstd}
On Windows, Stata keeps {cmd:stmutate.jar} locked once {cmd:mutrun} has used it. Type {cmd:discard} (or restart Stata)
before {cmd:net install ..., replace}.


{title:Description}

{pstd}
A mutant is the command with one small, deliberate bug planted in it. If the
tests fail, the mutant is {it:killed}: the tests did their job. If they still
pass, it {it:survived}: the tests cannot tell the buggy code from the real
code. Mutation testing tests the tests.

{pstd}
{cmd:mutgen} proposes mutants from rules for the bugs that are typical of
ado and Mata code: comparisons, logic, arithmetic and constants, but also
missing values, the estimation sample ({cmd:touse}, {cmd:markout}, {cmd:esample()}), sort order and
{cmd:_n}, weights, macro evaluation, option
defaults, stored results, error checks and Mata matrix operators. It also
plants {it:coverage probes} that show which blocks no test reaches. An AI
assistant or a person can add hand-written mutants (rows with op {cmd:AI...})
to the same manifest: plausible bugs that still run, typically found by
reading the code against the help file.

{pstd}
{cmd:mutrun} first runs the unmutated code twice (the baseline), then runs
every mutant in a fresh batch Stata with the mutant first on the adopath, stops mutants that run too long, and writes
one result row per mutant.

{pstd}
Rule for survivors: a surviving mutant gets a new test, not a code change, unless a test shows that the current code
breaks the specification. Survivors that no input can detect are {it:equivalent}: mark them in the
manifest's status column so they are not run again.


{title:Stata 16}

{pstd}
Requires Stata 16 or later. The Java code (process launcher, time limits, parallel runs) is in
{cmd:stmutate.jar}, called through {cmd:javacall}, on
every Stata version: there are no embedded {cmd:java:} blocks. Stata 16
support is assumed, not confirmed: it has been written for Stata 16 but not
run on a Stata 16 installation. On Windows a used jar stays locked until
{cmd:discard} or a restart.


{marker conventions}{...}
{title:Test file conventions}

{pstd}
{cmd:mutrun} runs your test do-file as it is. To get the most out of it:

{phang2}- collect failed test ids in a global ({cmd:FAILS} by default, see {cmd:mutrun}'s {cmd:failglobal()}), and
"id:rc" pairs in {cmd:$MUT_RCS}, so a kill can be told apart as a failed assertion (rc 9) or a crash;{p_end}
{phang2}- skip uploads and notifications when the environment variable {cmd:MUTRUN_ACTIVE} is set
({cmd:local a : environment MUTRUN_ACTIVE});{p_end}
{phang2}- do not depend on the working directory: each mutant runs in its own temporary folder;{p_end}
{phang2}- be deterministic ({cmd:set seed}); the baseline must pass twice;{p_end}
{phang2}- optionally read {cmd:MUTRUN_TIER} ({cmd:quick} or what {cmd:mutrun}'s {cmd:tier()} says) to run a shorter
set.{p_end}

{pstd}
A {cmd:runtest} helper that does this:

{phang2}{cmd:program define runtest}{p_end}
{phang3}{cmd:gettoken id 0 : 0}{p_end}
{phang3}{cmd:capture noisily `0'}{p_end}
{phang3}{cmd:local rc = _rc}{p_end}
{phang3}{cmd:if `rc' {c -(}}{p_end}
{phang3}{cmd:    global FAILS "$FAILS `id'"}{p_end}
{phang3}{cmd:    global MUT_RCS "$MUT_RCS `id':`rc'"}{p_end}
{phang3}{cmd:{c )-}}{p_end}
{phang2}{cmd:end}{p_end}


{title:Adopath}

{pstd}
Every folder added to the adopath during a run is removed again when it has
no further role, also after an error or Break: in each batch run by
{cmd:mutrun_wrap.do}, and in your session by {cmd:mutrun}, which reports the
adopath at the start and the end and sets {cmd:r(adopath_ok)}.


{title:Files}

{phang2}{cmd:mutgen.ado}, {cmd:mutrun.ado}, {cmd:mutdata.ado}, help files, {cmd:stmutate_guide.sthlp}{p_end}
{phang2}{cmd:mutrun_wrap.do}: the do-file each batch Stata runs{p_end}
{phang2}{cmd:stmutate.jar}: the Java launcher (Java 8 bytecode; source in {cmd:jar/MutLaunch.java}){p_end}
{phang2}{cmd:mutant_prompt.md}: a prompt for an AI reviewer that proposes {cmd:AI} mutants
(ancillary: {cmd:net get}){p_end}
{phang2}{cmd:mutdemo.ado}: the toy command of the tutorial (installed); {cmd:test_mutdemo.do}: its test file
(ancillary: {cmd:net get}){p_end}


{title:AI disclosure}

{pstd}
These commands were developed using substantial work from Claude AI
(Anthropic), with human supervision.


{title:Author}

{pstd}
Barna Szab{c o'}-S{c o:}derberg, Karolinska Institutet


{title:Also see}

{psee}
{help stmutate_guide}, {helpb mutgen}, {helpb mutrun}, {helpb mutdata}
{p_end}
