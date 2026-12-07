* mutrun_wrap.do -- stmutate 0.1.5, 07dec2026
* Run by mutrun in a separate batch Stata, once per mutant (and twice for the
* baseline). Do not run it by hand. Parameters come in environment variables
* set by mutrun's Java launcher (MUTRUN_*); the job folder holds load.txt (the
* mutated files to load-check) and, with mutrun's mlib(), mata.txt.
* The result is written to result.txt in the job folder.
* Adopath rule: every folder added here is removed again after the test.

version 16
set more off
local mr_jd   : environment MUTRUN_JOBDIR
local mr_dev  : environment MUTRUN_DEV
local mr_test : environment MUTRUN_TEST
local mr_fg   : environment MUTRUN_FAILG
local mr_mlib : environment MUTRUN_MLIB
if `"`mr_fg'"' == "" local mr_fg FAILS
local mr_mut `"`mr_jd'/ado"'
cd `"`mr_jd'"'

* ---- processors (Stata/MP): from mutrun's processors(), default 1; 0 keeps
*      Stata's default. Not MP: set processors fails, which is harmless. ----
local mr_procs 1
capture confirm file `"`mr_jd'/procs.txt"'
if !_rc {
    tempname mr_ph
    file open `mr_ph' using `"`mr_jd'/procs.txt"', read text
    file read `mr_ph' mr_procs
    file close `mr_ph'
}
if "`mr_procs'" != "0" & "`mr_procs'" != "" capture set processors `mr_procs'

local mr_ap0 `"`c(adopath)'"'
* more source folders from mutrun's dirs() (dirs.txt): after dir()
local mr_xd ""
capture confirm file `"`mr_jd'/dirs.txt"'
if !_rc {
    tempname mr_dh
    file open `mr_dh' using `"`mr_jd'/dirs.txt"', read text
    file read `mr_dh' mr_line
    while r(eof) == 0 {
        if `"`mr_line'"' != "" local mr_xd `"`mr_xd' `"`mr_line'"'"'
        file read `mr_dh' mr_line
    }
    file close `mr_dh'
}
* ++ prepends: the last added comes first -> order mutant, dir(), dirs()
local mr_xdr ""
foreach mr_p of local mr_xd {
    local mr_xdr `"`"`mr_p'"' `mr_xdr'"'
}
foreach mr_p of local mr_xdr {
    adopath ++ `"`mr_p'"'
}
adopath ++ `"`mr_dev'"'
adopath ++ `"`mr_mut'"'
local mr_load 0

* ---- load check: a mutant that does not even load is "stillborn" ----------
tempname mr_fh
capture confirm file `"`mr_jd'/load.txt"'
if !_rc {
    file open `mr_fh' using `"`mr_jd'/load.txt"', read text
    file read `mr_fh' mr_line
    while r(eof) == 0 {
        if `"`mr_line'"' != "" & `mr_load' == 0 {
            capture noisily run `"`mr_mut'/`mr_line'"'
            if _rc local mr_load = _rc
        }
        file read `mr_fh' mr_line
    }
    file close `mr_fh'
}
discard
capture mata: mata clear

* ---- optional Mata library rebuilt from the (mutated) .mata sources --------
if `"`mr_mlib'"' != "" & `mr_load' == 0 {
    capture noisily {
        file open `mr_fh' using `"`mr_jd'/mata.txt"', read text
        file read `mr_fh' mr_line
        while r(eof) == 0 {
            if `"`mr_line'"' != "" run `"`mr_line'"'
            file read `mr_fh' mr_line
        }
        file close `mr_fh'
        mata: mata mlib create l`mr_mlib', dir(`"`mr_mut'"') replace
        mata: mata mlib add l`mr_mlib' *()
        mata: mata mlib index
        mata: mata clear
    }
    if _rc {
        local mr_load = _rc
        capture file close `mr_fh'
    }
}

* ---- the test file -----------------------------------------------------------
global `mr_fg' ""
global MUT_RCS ""
* kill history (mutrun history()): the tests to run first, in this order
* (order.txt); the test file may report its test times in MUT_TIMES
* ("id:seconds ..."), which mutrun keeps for the baseline runs
global MUT_ORDER ""
global MUT_TIMES ""
capture confirm file `"`mr_jd'/order.txt"'
if !_rc {
    file open `mr_fh' using `"`mr_jd'/order.txt"', read text
    file read `mr_fh' mr_line
    file close `mr_fh'
    global MUT_ORDER `"`mr_line'"'
}
local mr_trc 0
if `mr_load' == 0 {
    capture noisily do `"`mr_test'"'
    local mr_trc = _rc
}
local mr_fails `"${`mr_fg'}"'
local mr_rcs `"$MUT_RCS"'
local mr_times `"$MUT_TIMES"'

* ---- adopath clean-up: remove what this file added -------------------------
foreach mr_p in mr_mut mr_dev {
    capture adopath - `"``mr_p''"'
    * c(adopath) lists entries in compound quotes: look for the quoted path
    if strpos(`"`mr_ap0'"', char(96) + char(34) + `"``mr_p''"' + char(34) + char(39)) {
        * it was there before this file ran: put it back
        capture adopath + `"``mr_p''"'
    }
}
foreach mr_p of local mr_xd {
    capture adopath - `"`mr_p'"'
    if strpos(`"`mr_ap0'"', char(96) + char(34) + `"`mr_p'"' + char(34) + char(39)) {
        capture adopath + `"`mr_p'"'
    }
}

* ---- result ------------------------------------------------------------------
tempname mr_out
file open `mr_out' using `"`mr_jd'/result.txt"', write text replace
file write `mr_out' "load=`mr_load'" _n
file write `mr_out' "rc=`mr_trc'" _n
file write `mr_out' `"fails=`mr_fails'"' _n
file write `mr_out' `"rcs=`mr_rcs'"' _n
file write `mr_out' `"times=`mr_times'"' _n
file write `mr_out' "adopath_restored=" (`"`c(adopath)'"' == `"`mr_ap0'"') _n
file close `mr_out'
