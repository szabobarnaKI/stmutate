* test_mutdemo.do -- quick tests of mutdemo, the toy command of the stmutate
* tests. mutrun runs this file once per mutant (in a batch Stata).
* It follows the stmutate test conventions:
*   - failed test ids go to $FAILS, and "id:rc" pairs to $MUT_RCS
*   - no upload or notification when MUTRUN_ACTIVE is set (mutrun's runs)
*   - no dependence on the working directory

version 16
clear all
set more off
local mr_active : environment MUTRUN_ACTIVE
capture log close tlog
log using "mutdemo_test.log", text replace name(tlog)
di "Stata " c(stata_version) " on " c(os)
which mutdemo

global FAILS ""
global MUT_RCS ""
global MUT_TIMES ""
capture program drop runtest
program define runtest
    gettoken id 0 : 0
    di as txt _n "{hline 10} test `id' {hline 10}"
    local t0 = clock(c(current_time), "hms")
    capture noisily `0'
    local rc = _rc
    * test time for mutrun's kill history (MUT_TIMES, "id:seconds")
    global MUT_TIMES "$MUT_TIMES `id':`=round((clock(c(current_time), "hms") - `t0') / 1000)'"
    if `rc' {
        di as err "  -> test `id' FAILED (rc = `rc')"
        global FAILS "$FAILS `id'"
        global MUT_RCS "$MUT_RCS `id':`rc'"
    }
    else di as res "  -> test `id' passed"
end

capture program drop t1
program define t1
    * known answer: mean price in auto.dta
    sysuse auto, clear
    mutdemo price
    assert r(N) == 74
    assert reldif(r(mean), 6165.256756756757) < 1e-10
end

capture program drop t2
program define t2
    * missing values are left out (rep78 has 5 missing)
    sysuse auto, clear
    mutdemo rep78
    assert r(N) == 69
    assert reldif(r(mean), 235/69) < 1e-10
end

capture program drop t3
program define t3
    * if qualifier: foreign cars only
    sysuse auto, clear
    quietly summarize price if foreign
    local m = r(mean)
    mutdemo price if foreign
    assert r(N) == 22
    assert reldif(r(mean), `m') < 1e-10
end

capture program drop t4
program define t4
    * frequency weights give the same result as expanded data
    sysuse auto, clear
    generate w = 1 + mod(_n, 3)
    mutdemo price [fweight = w]
    local n1 = r(N)
    local m1 = r(mean)
    local lb1 = r(lb)
    expand w
    mutdemo price
    assert r(N) == `n1'
    assert reldif(r(mean), `m1') < 1e-10
    assert reldif(r(lb), `lb1') < 1e-10
end

capture program drop t5
program define t5
    * confidence interval: known formula, and level(90) is narrower
    sysuse auto, clear
    quietly summarize price
    local half = invnormal(0.975) * r(sd) / sqrt(r(N))
    mutdemo price
    assert reldif(r(ub) - r(mean), `half') < 1e-10
    assert reldif(r(mean) - r(lb), `half') < 1e-10
    local w95 = r(ub) - r(lb)
    mutdemo price, level(90)
    assert r(ub) - r(lb) < `w95'
end

capture program drop t6
program define t6
    * fewer than 2 observations: error 2001
    sysuse auto, clear
    rcof "noisily mutdemo price in 1" == 2001
end

* under mutrun history(): the tests in $MUT_ORDER first, in that order
local tl 1 2 3 4 5 6
if "$MUT_ORDER" != "" {
    local mo $MUT_ORDER
    local mo : list mo & tl
    local tl : list tl - mo
    local tl `mo' `tl'
    di as txt "test order from mutrun's kill history: `tl'"
}
foreach k of local tl {
    runtest `k' t`k'
}

di as txt _n "Failed tests: $FAILS"
local rc = ("$FAILS" != "") * 9
log close tlog
exit `rc'
