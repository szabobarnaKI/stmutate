{smcl}
{* *! version 0.1.5  10dec2026}{...}
{title:Title}

{phang}
{bf:mutgen} {hline 2} Write a mutation manifest for the source files of a command, and optionally lint them for Stata 16


{title:Syntax}

{p 8 16 2}
{cmd:mutgen} {it:files} [{cmd:,} {it:options}]

{pstd}
{it:files} are {cmd:.ado} and {cmd:.mata} files, relative to {cmd:dir()};
wildcards are allowed ({cmd:mycmd*.ado}). A file in another folder (e.g. a helper
ado the command calls) can be given with its absolute path; {cmd:mutrun} then
needs that folder in {opt dirs()}.

{synoptset 22 tabbed}{...}
{synopthdr}
{synoptline}
{synopt:{opt sav:ing(file)}}manifest to write (tab-separated); required unless {opt lintonly}{p_end}
{synopt:{opt replace}}replace it; statuses, notes and AI rows in the old file are kept{p_end}
{synopt:{opt dir(folder)}}folder of the source files; default the working directory{p_end}
{synopt:{opt max(#)}}at most # generated mutants besides the coverage probes; default 150, at most 999; probes and mutants share ids 1-999, so # is lowered to 999 minus the probes when needed (message; {cmd:r(max_eff)}){p_end}
{synopt:{opt seed(#)}}seed of the sampling; default 20261206{p_end}
{synopt:{opt op:erators(list)}}only these operator groups, e.g. {cmd:operators(SMP MIS WGT COV)}{p_end}
{synopt:{opt nocov}}no coverage probes{p_end}
{synopt:{opt noeq:uiv}}do not apply the known-equivalent rules (see {it:Known-equivalent rules}){p_end}
{synopt:{opt stats(file)}}operator yield from earlier commands ({cmd:knowledge/mutation_stats.csv}); weights the sampling{p_end}
{synopt:{opt lint16}}also lint the source files for features newer than Stata 16 (off by default){p_end}
{synopt:{opt lint:only}}only lint (Stata 16 rules included), write no manifest{p_end}
{synopt:{opt lintf:ile(file)}}extra lint rules: one per line, regular expression {it:tab} message{p_end}
{synopt:{opt test:lint(file)}}also lint a test file for error tests that check only for a nonzero return code{p_end}
{synoptline}


{title:Description}

{pstd}
{cmd:mutgen} reads the source files, skips comments, strings, macro
references and {cmd:java:}/{cmd:python:} blocks, and proposes one-change
mutants inside programs and Mata functions. Each manifest row says where the
change goes (file, line, column, length), what it replaces ({it:orig}) and
with what ({it:repl}). {cmd:mutrun} applies one row at a time to a temporary
copy; the source files are never changed.

{pstd}
Operator groups:

{p2colset 5 12 14 2}{...}
{p2col:REL}{cmd:==} {cmd:!=} {cmd:<} {cmd:<=} {cmd:>} {cmd:>=} swapped{p_end}
{p2col:LOG}{cmd:&} and {cmd:|} (Mata: {cmd:&&} and {cmd:||}) swapped; the {cmd:|} of a Mata range subscript {cmd:[| a \ b |]} is skipped (0.1.4); a unary {cmd:&} (Mata address-of) is skipped (0.1.5){p_end}
{p2col:NEG}a {cmd:!} removed{p_end}
{p2col:ARI}{cmd:+}/{cmd:-} and {cmd:*}/{cmd:/} swapped; a {cmd:+} next to a string literal or a string function call ({cmd:strofreal(}, {cmd:substr(}, ...) is skipped, it joins strings (0.1.4); in Mata also a {cmd:+} next to a name declared {cmd:string}, a subscripted string or a call of a string function (0.1.5); in Stata lines wildcards and ranges ({cmd:egen} {cmd:rowmean(x*)}, {cmd:x1-x3}, {cmd:in 2/5}, {cmd:forvalues i = 1/3}) are no arithmetic (0.1.5){p_end}
{p2col:CON}integers {c 177}1; 0.975, 1.96, 0.05, 1e-8 and other constants changed{p_end}
{p2col:MIS}{cmd:& !missing()} and {cmd:& x < .} conditions removed (with the whole {cmd:&&} in Mata, 0.1.5){p_end}
{p2col:XMS}extended missing values: {cmd:x < .} to {cmd:x != .}, {cmd:x >= .} to {cmd:x == .}, {cmd:missing(x)} to {cmd:(x == .)} (not for a Mata string, 0.1.5){p_end}
{p2col:SMP}{cmd:markout} lines, {cmd:if `touse'} and {cmd:esample(`touse')} removed{p_end}
{p2col:SRT}the sort part of {cmd:bysort g (t):} removed; {cmd:_n}/{cmd:_N} and {cmd:_n-1}/{cmd:_n+1} swapped{p_end}
{p2col:WGT}{cmd:[`weight'`exp']} removed; {cmd:fweight} to {cmd:aweight}{p_end}
{p2col:MAC}{cmd:local x = exp} becomes {cmd:local x exp}{p_end}
{p2col:OPT}numeric option defaults +1; {cmd:`level'} replaced by 95{p_end}
{p2col:RET}a {cmd:return}/{cmd:ereturn} line (Mata: {cmd:st_numscalar("r(...)")} etc.) deleted{p_end}
{p2col:ERR}{cmd:confirm}, {cmd:error}, {cmd:exit #} deleted; a {cmd:capture} prefix removed (not of {cmd:capture {c -(}}); Mata {cmd:_error()} deleted{p_end}
{p2col:DEL}a {cmd:generate}, {cmd:replace}, {cmd:scalar}, {cmd:local x =} ... line (Mata: an assignment) deleted; never a Mata statement that spans lines or the body of a bare {cmd:if}/{cmd:else}/{cmd:for}/{cmd:while} line, nor in a {cmd:#delimit ;} block (0.1.5){p_end}
{p2col:MAT}Mata {cmd::*} to {cmd:*}, {cmd::/} to {cmd:/}, a transpose removed (not before a name, {cmd:X'X}; 0.1.5), {cmd:rows()}/{cmd:cols()} and {cmd:invsym()}/{cmd:cholinv()} swapped{p_end}
{p2col:VAR}{cmd:sqrt()} removed (a variance used as a standard error){p_end}
{p2col:COV}{cmd:exit 9999} (Mata: {cmd:_error(9999)}) inserted at the start of a block: a coverage probe{p_end}
{p2colreset}{...}

{pstd}
Lint: embedded {cmd:java:} blocks, {cmd:collect}, the Stata 17 {cmd:table}
syntax, {cmd:etable}, {cmd:dtable}, {cmd:fralias}, {cmd:version} above 16,
and Mata {cmd:_error()} messages over 100 characters. {cmd:version 16} does
not stop code from calling newer commands, so this check is separate.
The Stata 16 rules run only with {opt lint16} or {opt lintonly}: stmutate
itself must run on Stata 16, but the command under test need not (a command
for Stata 19 is tested as it is). Mata {cmd:_error()} lengths, {opt lintfile()}
rules and {opt testlint()} are always checked.

{pstd}
Hand-written mutants: add rows with ids 1000 and up and op {cmd:AI}
(or {cmd:AI-}{it:anything}). {it:col} {cmd:find} replaces the first match of
{it:orig} on the line; {it:col} 0 inserts {it:repl} as new line(s) before the
line; {cmd:\n} in {it:repl} starts a new line. Status values {cmd:equivalent},
{cmd:skip}, {cmd:tolerated} and {cmd:dead} are not run; {cmd:gap} (a known
gap still to close) is.


{marker equivrules}{...}
{title:Known-equivalent rules}

{pstd}
Candidates that match a rule below are not sampled. They are written at the
end of the manifest (ids after the sampled ones) with status {cmd:equivalent}
({cmd:tolerated} for DISP) and the note {cmd:rule }{it:TAG}{cmd::} ..., so
{cmd:mutrun} does not run them. Clear the status to run one; {opt noequiv}
turns the rules off. A status or note that an earlier manifest gave the
same mutant wins. The rules were measured on the stcoxem rounds: they
matched 13 survivors that had been marked equivalent or tolerated by hand,
and no killed mutant.

{p2colset 5 16 18 2}{...}
{p2col:{cmd:XMSMATA}}XMS on a line of a Mata function that reads nothing from
Stata (no st_data(), st_view(), st_matrix(), st_numscalar(), st_local(), ...):
Mata's own numbers never hold .a-.z{p_end}
{p2col:{cmd:SMPTEMP}}SMP drops {cmd:if} {it:touse} from a {cmd:gen}/{cmd:egen}
of a tempvar that every other line of the program uses only together with
{it:touse}: values outside the sample are never read{p_end}
{p2col:{cmd:DISP}}CON/ARI inside a display directive ({cmd:_s()}, {cmd:_skip()},
{cmd:_col()}, {cmd:_column()}, {cmd:_dup()}, {cmd:_n()}, {cmd:_newline()}): spacing only{p_end}
{p2colreset}{...}

{pstd}
Verdicts given by hand ({cmd:equivalent}/{cmd:tolerated} in the status
column) are remembered by {cmd:mutrun}'s kill history; see {help mutrun}.

{title:Example}

{phang2}{cmd:. mutgen mycmd.ado mycmd_*.ado, saving(mycmd_mutants.tsv) replace stats(knowledge/mutation_stats.csv)}{p_end}
{phang2}{cmd:. mutgen mycmd.ado, lintonly testlint(test_mycmd.do)}{p_end}


{title:Stored results}

{p2colset 5 20 22 2}{...}
{p2col:{cmd:r(n)}}generated mutants written (including COV probes){p_end}
{p2col:{cmd:r(n_cov)}}coverage probes{p_end}
{p2col:{cmd:r(n_ai)}}AI rows kept from the earlier manifest{p_end}
{p2col:{cmd:r(n_cand)}}candidates before sampling{p_end}
{p2col:{cmd:r(n_lint)}}lint findings in the source files{p_end}
{p2col:{cmd:r(n_testlint)}}lint findings in the test file{p_end}
{p2col:{cmd:r(n_equiv)}}rule rows (known equivalent or tolerated; not sampled){p_end}
{p2col:{cmd:r(max_eff)}}max() as used (lowered when the COV probes need ids){p_end}
{p2col:{cmd:r(n_files)}}source files read{p_end}
{p2col:{cmd:r(saving)}}manifest{p_end}
{p2colreset}{...}


{title:Also see}

{psee}{help stmutate_guide:stmutate_guide} (how to do mutation testing), {helpb mutrun}, {helpb mutdata}, {helpb stmutate}{p_end}
