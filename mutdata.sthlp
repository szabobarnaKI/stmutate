{smcl}
{* *! version 0.1.0  06dec2026}{...}
{title:Title}

{phang}
{bf:mutdata} {hline 2} Run a command on broken copies of its test data and check its contract


{title:Syntax}

{p 8 16 2}
{cmd:mutdata} [{cmd:using} {it:filename}]{cmd:,} {opt cmd(command)} [{it:options}]

{synoptset 22 tabbed}{...}
{synopthdr}
{synoptline}
{synopt:{opt cmd(command)}}the command line to run, e.g. {cmd:cmd(mycmd y x1 x2, level(90))}{p_end}
{synopt:{opt var:s(varlist)}}numeric variables to break; default: the numeric variables named in {cmd:cmd()}{p_end}
{synopt:{opt op:erators(list)}}only these variant groups (see below){p_end}
{synopt:{opt seed(#)}}seed for the rows chosen and for every run of the command; default 20261206{p_end}
{synopt:{opt tol:erance(#)}}relative difference allowed between results; default 1e-7{p_end}
{synopt:{opt sav:ing(file)}}write one tab-separated row per variant{p_end}
{synopt:{opt replace}}replace that file{p_end}
{synoptline}


{title:Description}

{pstd}
{cmd:mutgen} and {cmd:mutrun} break the code and ask whether the tests notice.
{cmd:mutdata} breaks the {it:data} instead and asks whether the command
notices. It takes the data in {cmd:using} (or the data in memory), runs
{cmd:cmd()} on the intact data, then on one broken copy at a time, and
compares the numeric results in {cmd:r()} and {cmd:e()} and the elements of
{cmd:e(b)}. It also catches checks that were never written, which code
mutation cannot: there is nothing to mutate where a check is missing.

{pstd}
The runs happen in the current Stata session (no batch Statas, no adopath
change). The data in memory and the random-number state are restored at the
end. Before each run of the command the seed is set to {cmd:seed()}, so
commands that draw random numbers give comparable results.

{pstd}
Variant groups ({it:v}: each variable; {it:row}: one random row where {it:v} is not missing):

{p2colset 5 12 14 2}{...}
{p2col:DMIS}{it:v} set to {cmd:.} in {it:row}. Contract: the same result as dropping {it:row}, or a failure{p_end}
{p2col:DXMS}{it:v} set to {cmd:.a} in {it:row}. Same contract: extended missing values are missing too{p_end}
{p2col:DALM}{it:v} missing in every row. Contract: behaves like the data with no observations{p_end}
{p2col:DSTR}{it:v} turned into a string variable. Contract: the command fails{p_end}
{p2col:DSHF}rows shuffled. Contract: the same result{p_end}
{p2col:DCON}{it:v} constant (information only){p_end}
{p2col:DBIG}{it:v} set to 1e300 in {it:row} (information only){p_end}
{p2col:DEMP}no observations (information only){p_end}
{p2col:DONE}one observation (information only){p_end}
{p2colreset}{...}

{pstd}
Verdicts: {bf:ok} the contract holds; {bf:rejected} the command fails where it
could have run (e.g. it refuses any missing value; not a bug, but worth a
look); {bf:FLAG} a likely bug; {bf:info} no fixed expectation, read the rc and
the note; {bf:n/a} the variant could not be made. A Mata run-time error
(rc 3000-3999) is always flagged: the case should end with a clear error
message.

{pstd}
In a test file, assert the verdicts you expect, e.g.
{cmd:mutdata using testdata, cmd(mycmd y x)} followed by
{cmd:assert r(flagged) == 0}. Each flag is a missing test as much as a
possible bug: write the test that pins the behaviour down (see
{cmd:knowledge/test_patterns.md}).


{title:Stored results}

{p2colset 5 22 24 2}{...}
{p2col:{cmd:r(n)}}variants{p_end}
{p2col:{cmd:r(ok)}, {cmd:r(rejected)}, {cmd:r(flagged)}, {cmd:r(info)}, {cmd:r(notapplied)}}variants by verdict{p_end}
{p2col:{cmd:r(flags)}}flagged variants as {it:op}:{it:var}{p_end}
{p2col:{cmd:r(vars)}, {cmd:r(operators)}, {cmd:r(saving)}}as used{p_end}
{p2colreset}{...}


{title:Example}

{phang2}{cmd:. sysuse auto, clear}{p_end}
{phang2}{cmd:. mutdata, cmd(mutdemo price)}{p_end}


{title:Also see}

{psee}
{help stmutate_guide:stmutate_guide} (how to do mutation testing), {helpb stmutate}, {helpb mutgen}, {helpb mutrun}
{p_end}
