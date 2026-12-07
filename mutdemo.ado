*! version 1.0.0  06dec2026
*! mutdemo: toy command used by the stmutate tests (mean with a normal CI)
*! Ancillary file of the stmutate package (net get): the tutorial in help stmutate_guide.

program define mutdemo, rclass
    version 16
    syntax varname(numeric) [if] [in] [fweight] [, Level(cilevel) CENTer(real 0)]
    marksample touse
    quietly count if `touse'
    if r(N) < 2 {
        di as err "need at least 2 observations"
        exit 2001
    }
    tempvar d
    quietly generate double `d' = `varlist' - `center' if `touse'
    quietly summarize `d' [`weight'`exp'] if `touse'
    local n = r(N)
    tempname m se z
    scalar `m' = r(mean) + `center'
    scalar `se' = r(sd) / sqrt(`n')
    scalar `z' = invnormal(1 - (1 - `level'/100)/2)
    local note ""
    if `n' > 9999 {
        local note "large sample"
    }
    return scalar N = `n'
    return scalar mean = `m'
    return scalar lb = `m' - `z'*`se'
    return scalar ub = `m' + `z'*`se'
    return local note "`note'"
    di as txt "mean of `varlist' = " as res %9.0g `m'
end
