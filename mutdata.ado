*! version 0.1.0  06dec2026
*! mutdata: run a command on broken copies of its test data and check that
*!          it either fails cleanly or gives the result the contract implies
*!          (stmutate package)
*! Stata 16+: plain ado and Mata; runs in the current Stata session

program define mutdata, rclass
    version 16
    syntax [using/] , CMD(string asis) [ VARs(string) OPerators(string) ///
        SEED(integer 20261206) TOLerance(real 1e-7) SAVing(string) REPLACE ]

    local allops DMIS DXMS DALM DSTR DCON DBIG DEMP DONE DSHF
    if `"`operators'"' == "" local operators `allops'
    else {
        local operators = strupper(`"`operators'"')
        foreach o of local operators {
            if !`: list o in allops' {
                di as err "operators(): unknown group `o'; the groups are `allops'"
                exit 198
            }
        }
    }
    if `tolerance' <= 0 {
        di as err "tolerance() must be positive"
        exit 198
    }
    if `"`saving'"' != "" & "`replace'" == "" confirm new file `"`saving'"'

    local rng `"`c(rngstate)'"'
    preserve
    if `"`using'"' != "" quietly use `"`using'"', clear
    if _N == 0 {
        di as err "mutdata: the test data have no observations"
        exit 2000
    }

    * the variables to break: numeric variables named in cmd(), or vars()
    if `"`vars'"' == "" {
        local words = ustrregexra(`"`cmd'"', "[^A-Za-z0-9_]", " ")
        gettoken first words : words
        foreach w of local words {
            capture confirm numeric variable `w', exact
            if !_rc {
                if !`: list w in vars' local vars `vars' `w'
            }
        }
        if "`vars'" == "" {
            di as err "mutdata: no numeric variable of the data appears in cmd(); name them in vars()"
            exit 102
        }
    }
    else {
        unab vars : `vars'
        local num
        foreach v of local vars {
            capture confirm numeric variable `v'
            if _rc di as txt "(`v' is not numeric; skipped)"
            else local num `num' `v'
        }
        local vars `num'
        if "`vars'" == "" {
            di as err "mutdata: vars() holds no numeric variable"
            exit 102
        }
    }

    tempfile orig
    quietly save `"`orig'"'

    local rc 0
    nobreak {
        capture noisily break mata: _md_main()
        local rc = _rc
        capture set rngstate `rng'
        capture mata: _md_drop()
    }
    if `rc' exit `rc'

    return scalar n        = `md_n'
    return scalar ok       = `md_ok'
    return scalar rejected = `md_rej'
    return scalar flagged  = `md_flag'
    return scalar info     = `md_info'
    return scalar notapplied = `md_na'
    return local flags     `"`md_flags'"'
    return local vars      `"`vars'"'
    return local operators `"`operators'"'
    if `"`saving'"' != "" return local saving `"`saving'"'
end

version 16
mata:
mata set matastrict on

// ---- snapshots of the stored results --------------------------------------

void _md_put(string scalar name, transmorphic matrix x)
{
    pointer() scalar p

    if ((p = findexternal(name)) == NULL) p = crexternal(name)
    *p = x
}

transmorphic matrix _md_get(string scalar name)
{
    pointer() scalar p

    if ((p = findexternal(name)) == NULL) return(J(0, 1, .))
    return(*p)
}

void _md_drop()
{
    string colvector K
    real scalar i

    K = ("B", "V", "R")'
    for (i=1; i<=rows(K); i++) {
        if (findexternal("_md_n_" + K[i]) != NULL) rmexternal("_md_n_" + K[i])
        if (findexternal("_md_v_" + K[i]) != NULL) rmexternal("_md_v_" + K[i])
    }
}

// numeric scalars in r() and e(), and the elements of e(b)
void _md_snap(string scalar key)
{
    string colvector S, nm
    real colvector v
    real matrix b
    real scalar i

    nm = J(0, 1, "")
    v = J(0, 1, .)
    S = st_dir("r()", "numscalar", "*")
    for (i=1; i<=rows(S); i++) {
        nm = nm \ ("r(" + S[i] + ")")
        v = v \ st_numscalar("r(" + S[i] + ")")
    }
    S = st_dir("e()", "numscalar", "*")
    for (i=1; i<=rows(S); i++) {
        nm = nm \ ("e(" + S[i] + ")")
        v = v \ st_numscalar("e(" + S[i] + ")")
    }
    b = st_matrix("e(b)")
    if (rows(b) * cols(b) > 0) {
        b = vec(b)
        for (i=1; i<=rows(b); i++) {
            nm = nm \ ("e(b)[" + strofreal(i) + "]")
            v = v \ b[i]
        }
    }
    _md_put("_md_n_" + key, nm)
    _md_put("_md_v_" + key, v)
}

string scalar _md_num(real scalar x)
{
    return(strtrim(strofreal(x, "%12.0g")))
}

// "" when the two snapshots agree, else the first difference
string scalar _md_diff(string scalar a, string scalar b, real scalar tol)
{
    string colvector na, nb
    real colvector va, vb, k
    real scalar i, x, y

    na = _md_get("_md_n_" + a)
    va = _md_get("_md_v_" + a)
    nb = _md_get("_md_n_" + b)
    vb = _md_get("_md_v_" + b)
    for (i=1; i<=rows(na); i++) {
        k = selectindex(nb :== na[i])
        if (rows(k) == 0) return(na[i] + " is stored in one run only")
        x = va[i]
        y = vb[k[1]]
        if (x >= . && y >= .) continue
        if (x >= . || y >= . || reldif(x, y) > tol) {
            return(na[i] + " " + _md_num(x) + " vs " + _md_num(y))
        }
    }
    for (i=1; i<=rows(nb); i++) {
        if (!anyof(na, nb[i])) return(nb[i] + " is stored in one run only")
    }
    return("")
}

// names of the results that are missing (at most three)
string scalar _md_missing(string scalar key)
{
    string colvector nm
    real colvector v, k
    string scalar s
    real scalar i

    nm = _md_get("_md_n_" + key)
    v = _md_get("_md_v_" + key)
    k = selectindex(v :>= .)
    if (rows(k) == 0) return("")
    s = ""
    for (i=1; i<=min((rows(k), 3)); i++) s = s + (i > 1 ? " " : "") + nm[k[i]]
    if (rows(k) > 3) s = s + " ..."
    return(s)
}

// ---- running the command ---------------------------------------------------

real scalar _md_exec(string scalar cmd, real scalar seed, string scalar key)
{
    real scalar rc

    st_rclear()
    st_eclear()
    stata("set seed " + strofreal(seed))
    rc = _stata(cmd, 1)
    _md_snap(key)
    return(rc)
}

// load the original data and apply the preparation commands;
// returns 0, or the rc of the preparation command that failed
real scalar _md_load(string scalar orig, string colvector prep)
{
    real scalar i, rc

    stata("quietly use " + char(34) + orig + char(34) + ", clear")
    for (i=1; i<=rows(prep); i++) {
        if (prep[i] == "") continue
        rc = _stata(prep[i], 1)
        if (rc) return(rc)
    }
    return(0)
}

// ---- main ------------------------------------------------------------------

void _md_main()
{
    string scalar cmd, orig, op, v, sr, verdict, note, savef, mis, d, flags, id
    string colvector V, prep, refp, line
    string rowvector O
    string matrix T
    real colvector R, x, idx
    real scalar seed, tol, i, j, nv, rcb, rcv, rcr, rc, ntot
    real scalar nok, nrej, nfl, ninf, nna, fh, perv

    cmd = st_local("cmd")
    orig = st_local("orig")
    V = tokens(st_local("vars"))'
    O = tokens(st_local("operators"))
    seed = strtoreal(st_local("seed"))
    tol = strtoreal(st_local("tolerance"))
    savef = st_local("saving")
    nv = rows(V)

    // one row per variable, among its nonmissing values
    stata("set seed " + strofreal(seed))
    R = J(nv, 1, .)
    for (j=1; j<=nv; j++) {
        x = st_data(., V[j])
        idx = selectindex(x :< .)
        if (rows(idx)) R[j] = idx[ceil(runiform(1, 1) * rows(idx))]
    }

    printf("{txt}mutdata: {res}%s\n", cmd)
    printf("{txt}  data: %s observations; variables broken: {res}%s\n", strofreal(st_nobs()), invtokens(V'))

    // base run on the intact data
    rc = _md_load(orig, J(0, 1, ""))
    rcb = _md_exec(cmd, seed, "B")
    if (rcb) {
        errprintf("mutdata: the command fails on the intact data (rc %s); fix that first\n", strofreal(rcb))
        rc = _stata(cmd, 0)
        exit(459)
    }

    T = J(0, 8, "")
    ntot = 0
    for (i=1; i<=cols(O); i++) {
        op = O[i]
        perv = anyof(("DMIS", "DXMS", "DALM", "DSTR", "DCON", "DBIG"), op)
        for (j=1; j<=(perv ? nv : 1); j++) {
            v = (perv ? V[j] : "")
            sr = ((perv && R[j] < .) ? strofreal(R[j]) : "")
            prep = J(0, 1, "")
            refp = J(0, 1, "")
            rcv = .
            rcr = .
            verdict = ""
            note = ""
            ntot++
            id = strofreal(ntot)

            if (anyof(("DMIS", "DXMS", "DCON", "DBIG"), op) && sr == "") {
                T = T \ (id, op, v, "", "", "", "n/a", "no nonmissing value to change")
                continue
            }
            if (op == "DMIS") {
                prep = "quietly replace " + v + " = . in " + sr
                refp = "quietly drop in " + sr
            }
            else if (op == "DXMS") {
                prep = "quietly replace " + v + " = .a in " + sr
                refp = "quietly drop in " + sr
            }
            else if (op == "DALM") {
                prep = "quietly replace " + v + " = ."
                refp = "quietly drop if 1"
            }
            else if (op == "DSTR") {
                prep = "quietly tostring " + v + ", replace force"
            }
            else if (op == "DCON") {
                prep = "quietly replace " + v + " = " + v + "[" + sr + "]"
            }
            else if (op == "DBIG") {
                prep = ("quietly recast double " + v) \ ("quietly replace " + v + " = 1e300 in " + sr)
            }
            else if (op == "DEMP") {
                prep = "quietly drop if 1"
            }
            else if (op == "DONE") {
                prep = "quietly keep in 1"
            }
            else if (op == "DSHF") {
                prep = ("set seed " + strofreal(seed + 1)) \
                       "quietly generate double __md_u = runiform()" \
                       "sort __md_u" \
                       "drop __md_u"
            }

            rc = _md_load(orig, prep)
            if (rc) {
                T = T \ (id, op, v, sr, "", "", "n/a", "could not change the data (rc " + strofreal(rc) + ")")
                continue
            }
            rcv = _md_exec(cmd, seed, "V")
            if (rows(refp)) {
                rc = _md_load(orig, refp)
                rcr = _md_exec(cmd, seed, "R")
            }

            if (rcv >= 3000 && rcv <= 3999) {
                verdict = "FLAG"
                note = "Mata run-time error: the case is not caught with a clear error message"
            }
            else if (anyof(("DMIS", "DXMS", "DALM"), op)) {
                // contract: same as running on the data without those rows
                if (rcv && rcr) {
                    verdict = "ok"
                    note = (rcv == rcr ? "fails like the data without the row(s)" : "fails; without the row(s) rc " + strofreal(rcr))
                }
                else if (rcv) {
                    verdict = "rejected"
                    note = "fails, but runs on the data without the row(s)"
                }
                else if (rcr) {
                    verdict = "FLAG"
                    note = "runs, but the data without the row(s) fail (rc " + strofreal(rcr) + "): the missing value is used as data"
                }
                else {
                    d = _md_diff("V", "R", tol)
                    if (d == "") {
                        verdict = "ok"
                        note = "same result as dropping the row(s)"
                    }
                    else {
                        verdict = "FLAG"
                        note = "differs from dropping the row(s): " + d
                    }
                }
            }
            else if (op == "DSTR") {
                if (rcv) {
                    verdict = "ok"
                    note = "string variable rejected"
                }
                else {
                    verdict = "FLAG"
                    note = "runs with " + v + " as a string variable"
                }
            }
            else if (op == "DSHF") {
                if (rcv) {
                    verdict = "FLAG"
                    note = "fails after the rows are reordered"
                }
                else {
                    d = _md_diff("V", "B", tol)
                    if (d == "") {
                        verdict = "ok"
                        note = "same result in another row order"
                    }
                    else {
                        verdict = "FLAG"
                        note = "row order changes the result: " + d
                    }
                }
            }
            else {
                verdict = "info"
                if (rcv) note = "fails"
                else {
                    mis = _md_missing("V")
                    note = (mis == "" ? "runs" : "runs; missing results: " + mis)
                }
            }
            if (op == "DALM") sr = "all"
            T = T \ (id, op, v, sr, strofreal(rcv), (rcr < . ? strofreal(rcr) : ""), verdict, note)
        }
    }

    // ---- report ---------------------------------------------------------------
    printf("\n{txt}%4s  %-5s %-14s %6s %5s %6s  %-8s  %s\n", "id", "op", "variable", "row", "rc", "ref rc", "verdict", "note")
    printf("{txt}{hline 78}\n")
    for (i=1; i<=rows(T); i++) {
        printf("{txt}%4s  %-5s %-14s %6s %5s %6s  ", T[i, 1], T[i, 2], abbrev(T[i, 3], 14), T[i, 4], T[i, 5], T[i, 6])
        if (T[i, 7] == "FLAG") printf("{err}%-8s{txt}", T[i, 7])
        else printf("{res}%-8s{txt}", T[i, 7])
        printf("  %s\n", T[i, 8])
    }
    nok = sum(T[., 7] :== "ok")
    nrej = sum(T[., 7] :== "rejected")
    nfl = sum(T[., 7] :== "FLAG")
    ninf = sum(T[., 7] :== "info")
    nna = sum(T[., 7] :== "n/a")
    printf("{txt}{hline 78}\n")
    printf("{txt}%s variants: {res}%s{txt} ok, {res}%s{txt} rejected, ", strofreal(rows(T)), strofreal(nok), strofreal(nrej))
    if (nfl) printf("{err}%s flagged{txt}", strofreal(nfl))
    else printf("{res}0{txt} flagged")
    printf(", {res}%s{txt} for information, {res}%s{txt} not applicable\n", strofreal(ninf), strofreal(nna))
    printf("{txt}ok: the contract holds; rejected: fails where it could run; FLAG: a likely bug; info: no fixed expectation, check by hand\n")

    flags = ""
    for (i=1; i<=rows(T); i++) {
        if (T[i, 7] == "FLAG") flags = flags + (flags == "" ? "" : " ") + T[i, 2] + (T[i, 3] == "" ? "" : ":" + T[i, 3])
    }

    if (savef != "") {
        if (fileexists(savef)) unlink(savef)
        fh = fopen(savef, "w")
        fput(fh, "# mutdata results; command: " + cmd)
        fput(fh, invtokens(("id", "op", "var", "row", "rc", "ref_rc", "verdict", "note"), char(9)))
        for (i=1; i<=rows(T); i++) {
            line = T[i, .]'
            fput(fh, invtokens(line', char(9)))
        }
        fclose(fh)
        printf("{txt}Results written to %s\n", savef)
    }

    st_local("md_n", strofreal(rows(T)))
    st_local("md_ok", strofreal(nok))
    st_local("md_rej", strofreal(nrej))
    st_local("md_flag", strofreal(nfl))
    st_local("md_info", strofreal(ninf))
    st_local("md_na", strofreal(nna))
    st_local("md_flags", flags)
}

end
