*! version 0.1.12  10dec2026
*! mutrun: run the mutants of a mutgen manifest against a test file, each in
*!         its own batch Stata, and score the result (stmutate package)
*! Stata 16+: Java only through javacall + stmutate.jar (no java: blocks)

program define mutrun, rclass
    version 16
    syntax using/ , TEST(string) [ DIR(string) JOBS(string)         ///
        TIMEout(real 3) MINTimeout(integer 60) BASETimeout(integer 3600)  ///
        STATA(string) TIER(string) ONLY(numlist integer >0)              ///
        SURVivors(string) SAVing(string) REPLACE MLIB(name)               ///
        MATAfiles(string) FAILglobal(name) POLL(integer 500) KEEP         ///
        noBASEline noHIDE DIRS(string asis) PROCessors(integer 1) MAXJobs(integer 0) WINdow(integer 20) ///
        HISTory(string) LEARN(string) CPUlog(string) ]

    di as txt "mutrun 0.1.12 (stmutate)"

    * ---- checks -----------------------------------------------------------
    * jobs(): a number, or auto (the default; set after the jar reports
    * the processors, below)
    if inlist(`"`jobs'"', "", "auto") local jobs auto
    else {
        * 0.1.12 (R9): two ifs. Stata does not short-circuit |, so the second
        * condition was evaluated for jobs(abc) as a variable name: r(111), not 198
        capture confirm integer number `jobs'
        if _rc {
            di as err "jobs() must be auto or an integer of 1 or more"
            exit 198
        }
        if `jobs' < 1 {
            di as err "jobs() must be auto or an integer of 1 or more"
            exit 198
        }
    }
    if `timeout' <= 0 | `mintimeout' < 1 | `basetimeout' < 1 {
        di as err "timeout(), mintimeout() and basetimeout() must be positive"
        exit 198
    }
    if `poll' < 50 local poll 50
    * processors(): cores per batch Stata (Stata/MP); 0 = Stata's default.
    * Default 1: jobs() Statas then use jobs() cores (stmutate 0.1.1)
    if `processors' < 0 {
        di as err "processors() must be 0 or more"
        exit 198
    }
    if "`tier'" == "" local tier quick
    * the taskbar icon of the batch Statas is hidden by default (Windows
    * only); nohide shows it
    if "`hide'" == "nohide" | c(os) != "Windows" local hide ""
    else local hide hide
    if "`failglobal'" == "" local failglobal FAILS
    if `"`mlib'"' != "" & `"`matafiles'"' == "" {
        di as err "mlib() needs matafiles(): the .mata files that make up the library"
        exit 198
    }

    * folders and files as absolute paths
    if `"`dir'"' == "" local dir `"`c(pwd)'"'
    mata: st_local("dir", _mr_abs(st_local("dir"), st_global("c(pwd)")))
    capture mata: st_local("isdir", strofreal(direxists(st_local("dir"))))
    if "`isdir'" != "1" {
        di as err `"folder not found: `dir'"'
        exit 601
    }
    mata: st_local("using", _mr_abs(st_local("using"), st_global("c(pwd)")))
    confirm file `"`using'"'
    * dirs(): more source folders (helper ados that the command calls),
    * put on the batch Statas' adopath after dir(); removed again there
    local xdirs
    foreach d of local dirs {
        mata: st_local("dabs", _mr_abs(st_local("d"), st_global("c(pwd)")))
        mata: st_local("isdir", strofreal(direxists(st_local("dabs"))))
        if "`isdir'" != "1" {
            di as err `"dirs(): folder not found: `dabs'"'
            exit 601
        }
        local xdirs `"`xdirs'|`dabs'"'
    }
    mata: st_local("test", _mr_abs(st_local("test"), st_local("dir")))
    confirm file `"`test'"'
    if `"`survivors'"' != "" {
        mata: st_local("survivors", _mr_abs(st_local("survivors"), st_global("c(pwd)")))
        confirm file `"`survivors'"'
    }
    if `"`saving'"' == "" local saving "mutrun_results.tsv"
    mata: st_local("saving", _mr_abs(st_local("saving"), st_local("dir")))
    * CPU log (0.1.7): one row per job about 1-2 s after its start, plus
    * one per change of jobs; default <results>_cpu.tsv; cpulog(none) = off
    if `"`cpulog'"' == "" local cpulog = regexr(`"`saving'"', "[.]tsv$", "") + "_cpu.tsv"
    if `"`cpulog'"' == "none" local cpulog ""
    else mata: st_local("cpulog", _mr_abs(st_local("cpulog"), st_local("dir")))
    capture confirm file `"`saving'"'
    if !_rc & "`replace'" == "" & `"`learn'"' == "" {
        di as err `"`saving' already exists; use replace"'
        exit 602
    }
    * history(): kill history (0.1.5), relative to dir(); learn(): only add
    * the kills of an earlier results file to it, no run
    if `"`history'"' != "" {
        mata: st_local("history", _mr_abs(st_local("history"), st_local("dir")))
    }
    if `"`learn'"' != "" {
        if `"`history'"' == "" {
            di as err "learn() needs history()"
            exit 198
        }
        mata: st_local("learn", _mr_abs(st_local("learn"), st_global("c(pwd)")))
        confirm file `"`learn'"'
        mata: _mr_learn()
        return scalar hist_learned = `mro_learned'
        return scalar hist_skipped = `mro_lskipped'
        return scalar hist_rows    = `mro_hrows'
        return scalar hist_verdicts_learned = `mro_vlearned'
        return local  history `"`history'"'
        exit
    }

    * the Java plugin and the wrapper do-file come with the package
    capture findfile stmutate.jar
    if _rc {
        di as err "stmutate.jar not found on the adopath; reinstall the stmutate package"
        exit 601
    }
    capture findfile mutrun_wrap.do
    if _rc {
        di as err "mutrun_wrap.do not found on the adopath; reinstall the stmutate package"
        exit 601
    }
    local wrapsrc `"`r(fn)'"'
    mata: st_local("wrapsrc", _mr_abs(st_local("wrapsrc"), st_global("c(pwd)")))

    * the Stata executable for batch runs
    if `"`stata'"' == "" {
        mata: _mr_defexe()
    }
    else {
        local exe `"`stata'"'
        local flag = cond(c(os) == "Windows", "/e", "-b")
    }
    capture confirm file `"`exe'"'
    if _rc {
        di as err `"Stata executable not found: `exe'"'
        di as err "give its full path in stata(), e.g. stata(C:/Program Files/Stata19/StataMP-64.exe)"
        exit 601
    }

    * temporary root folder (deleted at the end unless keep)
    local tmp `"`c(tmpdir)'"'
    mata: st_local("tmp", _mr_abs(st_local("tmp"), st_global("c(pwd)")))
    local stamp = subinstr("`c(current_date)'_`c(current_time)'", ":", "", .)
    local stamp = subinstr("`stamp'", " ", "", .)
    local root `"`tmp'/mutrun_`stamp'"'

    local ap0 `"`c(adopath)'"'
    javacall MutLaunch info, jars(stmutate.jar)
    * jobs(auto): about a third of the logical processors, at least 1, at
    * most 4 (room for the desktop; on a 15 W laptop more jobs do not run
    * faster). Processors from c(processors_mach) (Stata/MP; missing on
    * other flavours), else from Java (availableProcessors(), logical).
    local jobsrc "jobs()"
    local mr_adapt 0
    if "`jobs'" == "auto" {
        local mr_adapt 1
        local ncpu .
        capture local ncpu = c(processors_mach)
        local jobsrc "auto: c(processors_mach) = `ncpu'"
        if missing(`ncpu') | `ncpu' < 1 {
            local ncpu = real("`mr_cpus'")
            local jobsrc "auto: Java availableProcessors() = `mr_cpus'"
        }
        if missing(`ncpu') | `ncpu' < 1 local ncpu 1
        local jobs = min(4, max(1, ceil(`ncpu'/3)))
        * adaptive range 1 to maxjobs() (default: the start value; 0.1.4).
        * stcoxem round 2 (2026-12-07): 8 jobs on the 15 W i5-1335U ran each
        * mutant about twice as long as 4 jobs, so no gain above 4; the
        * load of 8 single-core jobs on 12 logical processors is only ~67%,
        * so a plain "load < 70% -> more jobs" rule always climbed to the top.
        * Now: jobs go down when OTHER programs need the CPU and back up to
        * maxjobs() when they stop.
        * 0.1.10: default cap = the logical processors (the 85% rule on the
        * expected total load decides how far it really goes); maxjobs() overrides
        if `maxjobs' < 1 local maxjobs = max(`jobs', `ncpu')
        if `maxjobs' < `jobs' local maxjobs `jobs'
        local jobsrc "`jobsrc'; adaptive 1-`maxjobs' by the CPU load of other programs, at most one change per `window' s"
    }
    else local maxjobs `jobs'
    if `window' < 10 local window 10
    di as txt "Stata " c(stata_version) " on " c(os) "; Java " "`mr_java'" "; stmutate.jar " "`mr_jversion'"
    di as txt `"manifest: `using'"'
    di as txt `"test:     `test' (tier `tier')"'
    di as txt `"folder:   `dir'"'
    if `"`xdirs'"' != "" di as txt `"also:     "' subinstr(`"`xdirs'"', "|", " ", .)
    di as txt `"batch:    `exe' `flag'"'
    di as txt "jobs:     `jobs' (`jobsrc'), processors(`processors') each"
    di as txt "adopath at start: " `"`ap0'"'

    * ---- run; clean up whatever happens (error or Break) ------------------
    local rc 0
    nobreak {
        capture noisily break mata: _mr_run()
        local rc = _rc
        _mutrun_cleanup, root(`"`root'"') ap0(`"`ap0'"') `keep'
    }
    if `rc' {
        if `rc' == 1 di as err "mutrun: interrupted; running jobs were stopped and temporary files removed"
        exit `rc'
    }

    * ---- stored results (set by _mr_run() in locals mro_*) ----------------
    di as txt "adopath at end:   " `"`c(adopath)'"'
    local apok = (`"`c(adopath)'"' == `"`ap0'"')
    if !`apok' di as err "mutrun: the adopath differs from the start (see above)"
    foreach s in n killed killed_assert killed_error killed_unknown        ///
        killed_timeout survived stillborn badpatch noresult skipped        ///
        cov_reached cov_unreached base_sec timeout_sec timeout_rerun       ///
        timeout_unconfirmed {
        return scalar `s' = `mro_`s''
    }
    return scalar score        = `mro_score'
    return scalar score_notimeout = `mro_score_nt'
    return scalar jobs         = `mro_jobs_final'
    return scalar jobs_max     = `mro_jobs_max'
    return local  jobs_rates `"`mro_rates'"'
    return scalar assert_share = `mro_assert_share'
    return scalar adopath_ok   = `apok'
    return scalar hidden       = ("`mro_hidden'" == "1")
    return local survivors  `"`mro_survivors'"'
    return local unreached  `"`mro_unreached'"'
    if `"`history'"' != "" return local verdict_ids `"`mro_verdict_ids'"'
    if `"`history'"' != "" {
        foreach s in known similar rateonly ordered hit verdicts_learned verdict_skipped verdicts_dropped {
            return scalar hist_`s' = `mro_h_`s''
        }
        return local history `"`history'"'
    }
    return local saving     `"`saving'"'
    return local cpulog     `"`cpulog'"'
    return local manifest   `"`using'"'
end

program define _mutrun_cleanup
    syntax , root(string) ap0(string) [ keep ]
    capture javacall MutLaunch killall, jars(stmutate.jar)
    if _rc == 0 & "`mr_killed'" != "" & "`mr_killed'" != "0" {
        di as txt "mutrun: stopped `mr_killed' running job(s)"
    }
    if "`keep'" == "" {
        local mr_path `"`root'"'
        capture javacall MutLaunch rmtree, jars(stmutate.jar)
        if _rc | "`mr_rc'" != "0" di as err `"mutrun: could not delete `root'"'
    }
    else di as txt `"temporary files kept in `root'"'
    * adopath rule: remove any folder that was added during the run
    mata: _mr_adorestore(st_local("ap0"))
end


* ============================================================================
* Mata. Note: inside an ado-file, Mata lines get macro expansion, so the code
* below never writes a backtick or a dollar sign literally (char(96), char(36)).
* ============================================================================
mata:

struct _mr_cfg {
    string scalar dir, root, wrap, mlib
    string colvector xdirs
    string rowvector matafiles
    real scalar jobs, pollms, procs, adapt, jmin, jmax, window
    real colvector lvlsec, lvldone
    real scalar nchange, tbjobs, ncl, meas, ndown, pj, expt, ldhi, pjhi
    string scalar top
    string scalar partial, phead, cpulog
    real scalar tc0
    string matrix M
    string scalar hist
    string matrix H
    string colvector ord, ohow
    transmorphic scalar ctxc, linc
    real scalar cid, cfile, cline, ccol, clen, cop, corig, crepl
}

string scalar _mr_cq(string scalar s)
{
    return(char(96) + char(34) + s + char(34) + char(39))
}

string rowvector _mr_split(string scalar s, string scalar sep)
{
    string rowvector r
    string scalar t
    real scalar pos

    r = J(1, 0, "")
    t = s
    pos = strpos(t, sep)
    while (pos > 0) {
        r = r, substr(t, 1, pos-1)
        t = substr(t, pos+strlen(sep), .)
        pos = strpos(t, sep)
    }
    r = r, t
    return(r)
}

string scalar _mr_trimslash(string scalar p0)
{
    string scalar p

    p = p0
    while (strlen(p) > 1 & substr(p, -1, 1) == "/") {
        if (strlen(p) == 3 & substr(p, 2, 1) == ":") break
        p = substr(p, 1, strlen(p) - 1)
    }
    return(p)
}

// absolute path with / separators; p0 relative to base0 unless already absolute
string scalar _mr_abs(string scalar p0, string scalar base0)
{
    string scalar p, base

    p = subinstr(strtrim(p0), char(92), "/", .)
    base = _mr_trimslash(subinstr(strtrim(base0), char(92), "/", .))
    if (p == "" | p == ".") return(base)
    if (substr(p, 1, 2) == "./") p = substr(p, 3, .)
    if (!(substr(p, 1, 1) == "/" | substr(p, 2, 1) == ":" | substr(p, 1, 1) == "~")) {
        p = base + "/" + p
    }
    return(_mr_trimslash(p))
}

// file lines: CR removed, UTF-8 byte-order mark removed
string colvector _mr_lines(string scalar path)
{
    string colvector L

    L = cat(path)
    if (rows(L) == 0) return(L)
    L = subinstr(L, char(13), "", .)
    if (substr(L[1], 1, 3) == char(239) + char(187) + char(191)) L[1] = substr(L[1], 4, .)
    return(L)
}

void _mr_write(string scalar path, string colvector L)
{
    real scalar fh, i

    if (fileexists(path)) unlink(path)
    fh = fopen(path, "w")
    for (i=1; i<=rows(L); i++) fput(fh, L[i])
    fclose(fh)
}

// tab-separated file: lines starting with # skipped; first other line = header
string matrix _mr_readtsv(string scalar path, string rowvector H)
{
    string colvector L
    string rowvector f
    string matrix R
    real scalar i, k

    L = _mr_lines(path)
    H = J(1, 0, "")
    R = J(0, 0, "")
    for (i=1; i<=rows(L); i++) {
        if (strtrim(L[i]) == "" | substr(strltrim(L[i]), 1, 1) == "#") continue
        f = _mr_split(L[i], char(9))
        if (cols(H) == 0) {
            H = strlower(strtrim(f))
            R = J(0, cols(H), "")
            continue
        }
        if (cols(f) < cols(H)) f = f, J(1, cols(H) - cols(f), "")
        if (cols(f) > cols(H)) {
            // extra tabs: keep them in the last column
            for (k=cols(H)+1; k<=cols(f); k++) f[cols(H)] = f[cols(H)] + char(9) + f[k]
            f = f[|1 \ cols(H)|]
        }
        R = R \ f
    }
    return(R)
}

real scalar _mr_col(string rowvector H, string scalar name, real scalar must)
{
    real scalar i

    for (i=1; i<=cols(H); i++) if (H[i] == name) return(i)
    if (must) {
        errprintf("mutrun: the manifest has no column %s\n", name)
        exit(198)
    }
    return(0)
}

void _mr_defexe()
{
    string scalar sd, ed, exe, flag, os

    sd = subinstr(c("sysdir_stata"), char(92), "/", .)
    if (substr(sd, -1, 1) != "/") sd = sd + "/"
    os = c("os")
    if (c("MP")) ed = "MP"
    else if (c("SE")) ed = "SE"
    else ed = (c("stata_version") >= 17 ? "BE" : "IC")
    if (os == "Windows") {
        exe = sd + "Stata" + ed + (c("bit") == 64 ? "-64" : "") + ".exe"
        flag = "/e"
    }
    else if (os == "MacOSX") {
        exe = sd + "Stata" + ed + ".app/Contents/MacOS/stata" + (ed == "IC" ? "" : "-" + strlower(ed))
        flag = "-b"
    }
    else {
        exe = sd + "stata" + (ed == "IC" | ed == "BE" ? "" : "-" + strlower(ed))
        flag = "-b"
    }
    st_local("exe", exe)
    st_local("flag", flag)
}

// an entry of c(adopath) without its compound quotes
string scalar _mr_unq(string scalar e0)
{
    string scalar e

    e = strtrim(e0)
    if (substr(e, 1, 2) == char(96) + char(34) && substr(e, -2, 2) == char(34) + char(39)) {
        e = substr(e, 3, strlen(e) - 4)
    }
    return(e)
}

// adopath rule: remove every adopath entry that is not in ap0
void _mr_adorestore(string scalar ap0)
{
    string rowvector cur, old
    real scalar i, k, changed

    old = _mr_split(ap0, ";")
    for (k=1; k<=50; k++) {
        cur = _mr_split(c("adopath"), ";")
        changed = 0
        for (i=1; i<=cols(cur); i++) {
            if (!anyof(old, cur[i])) {
                if (_stata("adopath - " + _mr_cq(_mr_unq(cur[i])), 1) == 0) {
                    printf("{txt}mutrun: removed %s from the adopath\n", _mr_unq(cur[i]))
                    changed = 1
                }
                break
            }
        }
        if (!changed) break
    }
}

real scalar _mr_hasjava(string colvector L)
{
    real scalar i

    for (i=1; i<=rows(L); i++) {
        if (ustrregexm(L[i], "^\s*(java|python)\s*:?\s*" + char(36))) return(1)
    }
    return(0)
}

// L with lines a..b replaced by add (b = a-1: insert before line a).
// Written with if/else: no ?: with subscripts that may be out of range.
string colvector _mr_splice(string colvector L, real scalar a, real scalar b,
    string colvector add)
{
    string colvector R
    real scalar n

    n = rows(L)
    R = J(0, 1, "")
    if (a > 1) R = L[|1 \ a-1|]
    R = R \ add
    if (b < n) R = R \ L[|b+1 \ n|]
    return(R)
}

// apply one mutation to the lines L; returns "" or an error message
string scalar _mr_apply(string colvector L, real scalar ln, real scalar col0,
    real scalar len0, string scalar orig, string scalar repl, string scalar op)
{
    string scalar s, t, nw, NL
    string colvector add
    real scalar n, col, len

    NL = char(92) + "n"
    n = rows(L)
    col = col0
    len = len0
    if (ln >= . | ln < 1) return("bad line number")
    if (col == 0) {
        // insert new line(s) before line ln
        if (ln > n + 1) return("line " + strofreal(ln) + " is beyond the end of the file")
        if (strupper(substr(op, 1, 2)) == "AI") add = _mr_split(repl, NL)'
        else add = repl
        L = _mr_splice(L, ln, ln - 1, add)
        return("")
    }
    if (ln > n) return("line " + strofreal(ln) + " is beyond the end of the file")
    s = L[ln]
    t = subinstr(s, char(9), " ", .)
    if (col >= . | col < 0) {
        col = strpos(t, orig)
        if (col == 0) return("text not found on line " + strofreal(ln) + ": " + orig)
        len = strlen(orig)
    }
    if (substr(t, col, len) != orig) {
        return("line " + strofreal(ln) + " does not hold the manifest's text (" + orig + "); the source changed: rerun mutgen")
    }
    nw = substr(s, 1, col - 1) + repl + substr(s, col + len, .)
    if (strupper(substr(op, 1, 2)) == "AI" & strpos(nw, NL)) {
        add = _mr_split(nw, NL)'
        L = _mr_splice(L, ln, ln, add)
    }
    else L[ln] = nw
    return("")
}

// prepare the job folder; r = manifest row (0 = baseline). Returns "" or a message
string scalar _mr_prep(struct _mr_cfg scalar C, string scalar jid, real scalar r)
{
    string scalar jd, src, bn, msg, ext
    string colvector L, load, ml
    real scalar i

    jd = C.root + "/" + jid
    if (!direxists(jd)) (void) _mkdir(jd)
    if (!direxists(jd + "/ado")) (void) _mkdir(jd + "/ado")
    if (!direxists(jd + "/ado")) return("cannot create " + jd + "/ado")
    load = J(0, 1, "")
    bn = ""
    if (r > 0) {
        src = _mr_abs(C.M[r, C.cfile], C.dir)
        if (!fileexists(src)) return("source file not found: " + src)
        L = _mr_lines(src)
        msg = _mr_apply(L, strtoreal(C.M[r, C.cline]), strtoreal(C.M[r, C.ccol]),
            strtoreal(C.M[r, C.clen]), C.M[r, C.corig], C.M[r, C.crepl], C.M[r, C.cop])
        if (msg != "") return(msg)
        bn = pathbasename(src)
        _mr_write(jd + "/ado/" + bn, L)
        ext = strlower(pathsuffix(bn))
        if ((ext == ".ado" | ext == ".mata") & !_mr_hasjava(L)) load = bn
    }
    _mr_write(jd + "/load.txt", load)
    if (r > 0 & C.hist != "") {
        if (C.ord[r] != "") _mr_write(jd + "/order.txt", C.ord[r])
    }
    _mr_write(jd + "/procs.txt", strofreal(C.procs))
    _mr_write(jd + "/dirs.txt", (rows(C.xdirs) ? C.xdirs : J(0, 1, "")))
    if (C.mlib != "") {
        ml = J(0, 1, "")
        for (i=1; i<=cols(C.matafiles); i++) {
            src = _mr_abs(C.matafiles[i], C.dir)
            if (bn != "" & pathbasename(src) == bn) ml = ml \ (jd + "/ado/" + bn)
            else ml = ml \ src
        }
        _mr_write(jd + "/mata.txt", ml)
    }
    return("")
}

// read result.txt: (load, rc, fails, rcs) or "" if missing
string rowvector _mr_result(string scalar jd)
{
    string colvector L
    string rowvector R
    string scalar k
    real scalar i, p

    R = ("", "", "", "", "")
    if (!fileexists(jd + "/result.txt")) return(J(1, 0, ""))
    L = _mr_lines(jd + "/result.txt")
    for (i=1; i<=rows(L); i++) {
        p = strpos(L[i], "=")
        if (p == 0) continue
        k = substr(L[i], 1, p - 1)
        if (k == "load")  R[1] = strtrim(substr(L[i], p + 1, .))
        if (k == "rc")    R[2] = strtrim(substr(L[i], p + 1, .))
        if (k == "fails") R[3] = strtrim(substr(L[i], p + 1, .))
        if (k == "rcs")   R[4] = strtrim(substr(L[i], p + 1, .))
        if (k == "times") R[5] = strtrim(substr(L[i], p + 1, .))
    }
    return(R)
}

string scalar _mr_classify(string rowvector R)
{
    string rowvector t
    real scalar i, p, any9, anyrc

    if (cols(R) == 0) return("noresult")
    if (R[1] != "0") return("stillborn")
    if (R[2] == "0" & R[3] == "") return("survived")
    any9 = 0
    anyrc = 0
    t = tokens(R[4])
    for (i=1; i<=cols(t); i++) {
        p = strrpos(t[i], ":")
        if (p == 0) continue
        anyrc = 1
        if (substr(t[i], p + 1, .) == "9") any9 = 1
    }
    if (any9) return("killed-assert")
    if (anyrc) return("killed-error")
    if (R[3] != "") return("killed-unknown")
    return("killed-error")
}

// last lines of a text file, for diagnosis in the log
void _mr_tail(string scalar path, real scalar k)
{
    string colvector L
    real scalar i

    if (!fileexists(path)) {
        printf("{txt}  (no file %s)\n", path)
        return
    }
    L = _mr_lines(path)
    printf("{txt}  ---- last lines of %s ----\n", path)
    for (i=max((1, rows(L) - k + 1)); i<=rows(L); i++) printf("{txt}  | %s\n", L[i])
}

// run the jobs jid (manifest rows ridx; 0 = baseline) with at most C.jobs at once.
// Returns one row per job: status, seconds, fails, rcs, detail, load, rc
string matrix _mr_sched(struct _mr_cfg scalar C, string colvector jid,
    real colvector ridx, real scalar tlimit)
{
    string matrix R
    string rowvector D, f, res
    string scalar msg, what
    real scalar n, nxt, nrun, ndone, i, k, rc
    real colvector w, hid
    real scalar adapt, tlast, twin, dwin, now, ld, dt, L, jnew, tchg, a, nfin, tau
    real scalar Sb, sh, ldr, ttick, bm
    real rowvector st
    real colvector tst, smp

    n = rows(jid)
    R = J(n, 8, "")
    hid = J(n, 1, 0)
    nxt = 1
    nrun = 0
    ndone = 0
    st_local("mr_timeout", strofreal(tlimit))
    // adaptive jobs (jobs(auto)): only for the mutants, not the baseline
    adapt = (C.adapt & n > 2)
    now = .
    tlast = .
    twin = .
    tchg = .
    L = .
    tau = 15
    dt = .
    dwin = 0
    Sb = .
    ttick = .
    tst = J(n, 1, .)
    smp = J(n, 1, 0)
    while (ndone < n) {
        while (nrun < C.jobs & nxt <= n) {
            msg = _mr_prep(C, jid[nxt], ridx[nxt])
            if (msg != "") {
                R[nxt, 1] = "badpatch"
                R[nxt, 5] = msg
                ndone++
                printf("{txt}  %s: {err}not applied{txt}: %s\n", jid[nxt], msg)
                nxt++
                continue
            }
            st_local("mr_jid", jid[nxt])
            st_local("mr_jobdir", C.root + "/" + jid[nxt])
            st_local("mr_timeout", strofreal(_mr_tlim(C, tlimit)))
            hid[nxt] = (st_local("mr_hidden") == "1")
            rc = _stata("javacall MutLaunch start, jars(stmutate.jar)", 1)
            if (rc | st_local("mr_rc") != "0") {
                R[nxt, 1] = "noresult"
                R[nxt, 5] = "could not start Stata: " + st_local("mr_msg")
                printf("{err}  %s: could not start Stata: %s\n", jid[nxt], st_local("mr_msg"))
                ndone++
                nxt++
                continue
            }
            tst[nxt] = now
            smp[nxt] = (C.cpulog == "")
            nrun++
            nxt++
        }
        if (ndone >= n) break
        stata("sleep " + strofreal(C.pollms))
        rc = _stata("javacall MutLaunch poll, jars(stmutate.jar)", 1)
        if (rc) exit(rc)
        D = _mr_split(st_local("mr_done"), ";")
        // clock and CPU load at every poll (0.1.7: also without jobs(auto),
        // for the CPU log)
        now = strtoreal(st_local("mr_now")) / 1000
        if (C.tc0 >= . & now < .) C.tc0 = now
        dt = (tlast < . & now < . ? now - tlast : .)
        if (adapt) {
            if (dt < .) C.lvlsec[C.jobs] = C.lvlsec[C.jobs] + dt
            if (twin >= .) twin = now
            if (tchg >= .) tchg = now
        }
        // smoothed CPU load: exponential moving average of the poll
        // samples with a time constant of tau seconds, so the dip when
        // one job ends and the next starts does not count as idle.
        // 0.1.7: the share of the batch Statas is smoothed the same way
        // (Sb); before, the smoothed load was compared with the jobs running
        // at the decision, i.e. just after one had ended, so the load of the
        // job that had ended still counted as other programs (one job's
        // share, 8.3% on 12 logical processors). With true other load ~3%
        // that gave ~11% > the 10% needed to add a job, at every level: jobs
        // could only go down (stpaf wave 1, 2026-12-09: stuck at 1 job for
        // over an hour, Task Manager 11%).
        a = (dt < . & dt > 0 ? 1 - exp(-dt / tau) : 1)
        sh = min((1, nrun * max((1, C.procs)) / C.ncl))
        // 0.1.8: where the Java runtime can tell (Java 9+, Stata 17+), the
        // batch share is MEASURED: CPU time of the process trees of the
        // running jobs since the previous poll / (elapsed x logical
        // processors); otherwise (Java 8, first poll) the estimate above.
        bm = strtoreal(st_local("mr_batchcpu"))
        C.meas = (bm < . & bm >= 0)
        if (C.meas) sh = bm
        Sb = (Sb >= . ? sh : Sb + a * (sh - Sb))
        // 0.1.10: smoothed CPU share of ONE batch job (of all logical
        // processors), for the expected total load of one more job
        if (nrun > 0) C.pj = (C.pj >= . ? sh / nrun : C.pj + a * (sh / nrun - C.pj))
        C.top = st_local("mr_topother")
        ldr = strtoreal(st_local("mr_cpuload"))
        if (ldr < . & ldr >= 0) L = (L >= . ? ldr : L + a * (ldr - L))
        // 0.1.11: highest smoothed values since the last change; the expected
        // load uses them, because the smoothed values lag behind a rising load
        // (0.1.10 predicted 77% for the 8th job, the load became 85-90%)
        if (C.pj < .) C.pjhi = (C.pjhi >= . ? C.pj : max((C.pjhi, C.pj)))
        if (L < . & Sb < .) C.ldhi = (C.ldhi >= . ? L - Sb : max((C.ldhi, L - Sb)))
        tlast = now
        nfin = 0
        for (i=1; i<=cols(D); i++) {
            if (D[i] == "") continue
            f = _mr_split(D[i], "|")
            w = selectindex(jid :== f[1])
            if (length(w) == 0) continue
            k = w[1]
            R[k, 2] = f[3]
            if (f[2] == "timeout") {
                R[k, 1] = "killed-timeout"
            }
            else {
                res = _mr_result(C.root + "/" + jid[k])
                if (cols(res) == 0 && hid[k]) {
                    // hide did not work (this Stata does not know /i):
                    // switch it off and start this job (and any other job
                    // that was started hidden) again, visibly
                    if (st_local("mr_hidden") == "1") {
                        printf("{err}mutrun: the start with /i gave no result (exit code %s); continuing without hide\n", f[4])
                        st_local("mr_hidden", "0")
                        st_local("mr_flag", st_local("flag"))
                    }
                    hid[k] = 0
                    st_local("mr_jid", jid[k])
                    st_local("mr_jobdir", C.root + "/" + jid[k])
                    st_local("mr_timeout", strofreal(_mr_tlim(C, tlimit)))
                    rc = _stata("javacall MutLaunch start, jars(stmutate.jar)", 1)
                    tst[k] = now
                    if (!rc && st_local("mr_rc") == "0") continue
                }
                R[k, 1] = _mr_classify(res)
                if (cols(res)) {
                    R[k, 3] = res[3]
                    R[k, 4] = res[4]
                    R[k, 6] = res[1]
                    R[k, 7] = res[2]
                    R[k, 8] = res[5]
                }
            }
            nrun--
            ndone++
            if (adapt) {
                C.lvldone[C.jobs] = C.lvldone[C.jobs] + 1
                dwin++
                nfin++
            }
            what = jid[k]
            if (ridx[k] > 0) {
                what = what + " " + C.M[ridx[k], C.cop] + " " + C.M[ridx[k], C.cfile] + ":" + C.M[ridx[k], C.cline]
            }
            if (ridx[k] > 0 & C.hist != "") {
                if (C.ord[ridx[k]] != "") what = what + " [first " + tokens(C.ord[ridx[k]])[1] + ", " + C.ohow[ridx[k]] + "]"
            }
            printf("{txt}  [%g/%g] %s -> {res}%s{txt} (%s s)\n", ndone, n, what, R[k, 1], R[k, 2])
            // CPU log: end row (status and seconds of the job; nrun is after it)
            if (C.cpulog != "" & now < .) _mr_cpurow(C, _mr_cpuline(C, "end", jid[k], R[k, 1], now, strtoreal(R[k, 2]), nrun, ldr, L, sh, Sb))
            if (ridx[k] > 0 & C.partial != "") _mr_partial(C, ridx[k], R[k, .])
            displayflush()
        }
        // ---- CPU log: each running job once, at the first poll at least 1 s
        // after its start (poll() every 0.5 s by default: 1-1.5 s) -------
        if (C.cpulog != "" & now < .) {
            for (k=1; k<nxt; k++) {
                if (smp[k] | R[k, 1] != "") continue
                if (tst[k] >= .) tst[k] = now - C.pollms / 1000
                if (now - tst[k] < 1) continue
                smp[k] = 1
                what = jid[k]
                if (ridx[k] > 0) what = C.M[ridx[k], C.cop] + " " + C.M[ridx[k], C.cfile] + ":" + C.M[ridx[k], C.cline]
                _mr_cpurow(C, _mr_cpuline(C, "start", jid[k], what, now, now - tst[k], nrun, ldr, L, sh, Sb))
            }
        }
        // CPU log: a tick row every 5 s (CPU, jobs running, jobs targeted), so
        // idle slots, waits and the tail of the run can be read from the log
        if (C.cpulog != "" & now < .) {
            if (ttick >= . | now - ttick >= 5) {
                _mr_cpurow(C, _mr_cpuline(C, "tick", "", (nxt <= n ? "queue " + strofreal(n - nxt + 1) : "tail"), now, ., nrun, ldr, L, sh, Sb))
                ttick = now
            }
        }
        // ---- adapt jobs: decided at each finished mutant ------------------
        // Smoothed system CPU load (all processes) minus the share of the
        // running batch Statas (each processors() logical processors of
        // ncl) = the load of the user's other programs. Above 25% -> one job
        // less (at least 1), so the desktop stays responsive; below 10% ->
        // one more, up to maxjobs() (default: the start value). At most one
        // change per window() seconds (default 20), so the load can settle.
        // The rate per jobs level is logged (table at the end).
        if (adapt & nfin > 0 & now < . & tchg < . & L < . & nxt <= n) {
            if (now - tchg >= C.window) {
                ld = L - Sb
                jnew = C.jobs
                // 0.1.9: down above 40% (two decisions in a row), up below
                // 30%; the 25%/10% of 0.1.8 sat on a steady ~18% baseline
                // (system load with no batch job running was 20%), so the
                // count could only ratchet down. ld never goes below 0 in the rule.
                st = _mr_step(ld, C.jobs, C.jmin, C.jmax, C.pj, C.ndown, C.ldhi, C.pjhi)
                jnew = st[1]
                C.ndown = st[2]
                C.expt = st[3]
                if (jnew != C.jobs) C.ndown = 0
                C.ldhi = .
                C.pjhi = .
                if (jnew != C.jobs) {
                    printf("{txt}  (jobs %g -> %g: CPU %g%%, other programs %g%% (smoothed); %g done in %g s since last change = %4.1f per minute)\n",
                        C.jobs, jnew, round(100 * L), round(100 * max((0, ld))), dwin, round(now - twin),
                        (now > twin ? 60 * dwin / (now - twin) : 0))
                    C.nchange = C.nchange + 1
                    if (C.cpulog != "") _mr_cpurow(C, _mr_cpuline(C, "jobs", "", strofreal(C.jobs) + " -> " + strofreal(jnew), now, ., nrun, ldr, L, sh, Sb))
                    C.jobs = jnew
                    tchg = now
                    twin = now
                    dwin = 0
                }
            }
        }
    }
    return(R)
}

// CPU log (0.1.7): append one line
void _mr_cpurow(struct _mr_cfg scalar C, string scalar line)
{
    real scalar fh

    fh = fopen(C.cpulog, (fileexists(C.cpulog) ? "a" : "w"))
    fput(fh, line)
    fclose(fh)
}

// 0.1.9/0.1.10/0.1.11 step rule of jobs(auto). ld = other programs' smoothed load
// (0-1), pj = smoothed CPU share of one batch job, ndown = consecutive
// decisions above the down-limit. Returns (new jobs, new ndown, expected
// total load with one more job or missing).
//   down: other programs > 40% on two decisions in a row, above jmin
//   up:   expected = max(ld,0) + (jobs+1) x pj <= 85%, other programs < 35%
//         (under the down-limit, so an up-step cannot be followed by a
//         down-step for the same load), below jmax
real rowvector _mr_step(real scalar ld, real scalar jobs, real scalar jmin,
    real scalar jmax, real scalar pj, real scalar ndown, real scalar ldhi,
    real scalar pjhi)
{
    real scalar jnew, expt, ldx, pjx

    jnew = jobs
    ndown = (ld > 0.40 ? ndown + 1 : 0)
    // 0.1.11: expected load from the highest values since the last change
    ldx = max((0, ld, (ldhi < . ? ldhi : 0)))
    pjx = (pj < . ? max((pj, (pjhi < . ? pjhi : 0))) : .)
    expt = (pjx < . ? ldx + (jobs + 1) * pjx : .)
    if (ndown >= 2 & jobs > jmin) jnew = jobs - 1
    else if (expt < . & expt <= 0.85 & ld < 0.35 & jobs < jmax) jnew = jobs + 1
    if (jnew != jobs) ndown = 0
    return((jnew, ndown, expt))
}

string scalar _mr_cpuline(struct _mr_cfg scalar C, string scalar ev,
    string scalar job, string scalar what, real scalar now, real scalar age,
    real scalar nrun, real scalar ldr, real scalar L, real scalar sh,
    real scalar Sb)
{
    string scalar T

    T = char(9)
    return(ev + T + job + T + _mr_tsvfield(what) + T + strofreal(now - C.tc0, "%9.1f") + T
        + (age < . ? strofreal(age, "%5.2f") : "") + T + strofreal(C.jobs) + T + strofreal(nrun) + T
        + strofreal(ldr, "%6.3f") + T + strofreal(L, "%6.3f") + T + strofreal(sh, "%6.3f") + T
        + strofreal(Sb, "%6.3f") + T + strofreal(L - Sb, "%6.3f") + T + strofreal(C.expt, "%6.3f") + T + (C.meas ? "meas" : "est") + T + C.top)
}

// partial results (0.1.4): one line per finished mutant, in the format of
// the results file, so a run stopped by Break or a crash keeps what it did
// (usable with survivors()); removed when the run ends normally
void _mr_partial(struct _mr_cfg scalar C, real scalar k, string rowvector r)
{
    real scalar fh
    string scalar line

    if (!fileexists(C.partial)) {
        fh = fopen(C.partial, "w")
        fput(fh, C.phead)
        fput(fh, "id" + char(9) + "file" + char(9) + "line" + char(9) + "op" + char(9) + "orig" + char(9) + "repl" + char(9) + "status" + char(9) + "seconds" + char(9) + "fails" + char(9) + "rcs" + char(9) + "detail")
    }
    else fh = fopen(C.partial, "a")
    line = strtrim(C.M[k, C.cid]) + char(9) + C.M[k, C.cfile] + char(9) + C.M[k, C.cline] + char(9) + C.M[k, C.cop] + char(9) + _mr_tsvfield(C.M[k, C.corig]) + char(9) + _mr_tsvfield(C.M[k, C.crepl]) + char(9) + r[1] + char(9) + r[2] + char(9) + _mr_tsvfield(r[3]) + char(9) + _mr_tsvfield(r[4]) + char(9) + _mr_tsvfield(r[5])
    fput(fh, line)
    fclose(fh)
}

// time limit of a job started now: the limit from the baseline, scaled by
// the jobs running now against the jobs that ran during the baseline (more
// batch Statas at once -> each runs slower; mutrun 0.1.3)
real scalar _mr_tlim(struct _mr_cfg scalar C, real scalar tlimit)
{
    if (C.tbjobs <= 0 | C.tbjobs >= .) return(tlimit)
    return(ceil(tlimit * max((1, C.jobs / C.tbjobs))))
}

string scalar _mr_newroot(string scalar base)
{
    string scalar r
    real scalar k

    r = base
    k = 1
    while (direxists(r)) {
        k++
        r = base + "_" + strofreal(k)
    }
    return(r)
}

string scalar _mr_tsvfield(string scalar s)
{
    return(subinstr(subinstr(subinstr(s, char(9), " ", .), char(10), " ", .), char(13), " ", .))
}

// ---- kill history (0.1.5) ---------------------------------------------------
// history(): a tab-separated file that remembers which test killed which
// mutant. Key = file name, context (the program or Mata function the line
// sits in), op, orig, repl: it survives renumbered manifests and shifted
// lines. Before the run each mutant gets an order of tests (order.txt in its
// job folder; the wrapper puts it in global MUT_ORDER, and the test file runs
// those tests first):
//   1. known: the tests that killed a mutant with the same key (most kills first)
//   2. similar: up to 2 tests that killed the nearest mutants in the same
//      file (same program/function first, then by line distance)
//   3. every test that ever killed, by kills per second of test time (test
//      times from the baseline runs: global MUT_TIMES "id:sec ...")
// The verdict does not change: a mutant that passes these runs every other
// test too. After the run the kills and baseline test times are added.

// context of each line: the last program or Mata function started above it
string colvector _mr_ctxvec(string colvector L)
{
    string colvector c
    string scalar cur, nm
    real scalar i

    c = J(rows(L), 1, "")
    cur = ""
    for (i=1; i<=rows(L); i++) {
        if (ustrregexm(L[i], "^[ \t]*(pr|pro|prog|progr|progra|program)([ \t]+define)?[ \t]+([A-Za-z_][A-Za-z0-9_]*)")) {
            nm = ustrregexs(3)
            if (!anyof(("drop", "dir", "list", "define"), nm)) cur = nm
        }
        else if (ustrregexm(L[i], "^(real|string|void|transmorphic|numeric|pointer|struct|class|function|matrix|scalar)[A-Za-z0-9_ \t]*[ \t]([A-Za-z_][A-Za-z0-9_]*)[ \t]*\(")) {
            cur = ustrregexs(2)
        }
        c[i] = cur
    }
    return(c)
}

string scalar _mr_ctx(struct _mr_cfg scalar C, string scalar file, real scalar ln)
{
    string scalar p
    string colvector cv

    p = _mr_abs(file, C.dir)
    if (!asarray_contains(C.ctxc, p)) {
        if (fileexists(p)) asarray(C.ctxc, p, _mr_ctxvec(_mr_lines(p)))
        else asarray(C.ctxc, p, J(0, 1, ""))
    }
    cv = asarray(C.ctxc, p)
    if (ln >= . | ln < 1 | ln > rows(cv)) return("")
    return(cv[ln])
}

// key: file name (lower case, no folder), context, op, orig, repl
string rowvector _mr_hkey(struct _mr_cfg scalar C, string scalar file,
    real scalar ln, string scalar op, string scalar orig, string scalar repl)
{
    string scalar f

    f = subinstr(file, char(92), "/", .)
    f = strlower(substr(f, strrpos(f, "/") + 1, .))
    return((f, _mr_ctx(C, file, ln), strtrim(op), strtrim(_mr_tsvfield(orig)), strtrim(_mr_tsvfield(repl))))
}

void _mr_hread(struct _mr_cfg scalar C)
{
    string matrix M
    string rowvector Hh, nm
    real rowvector c
    real scalar j

    C.H = J(0, 12, "")
    if (C.hist == "") return
    if (!fileexists(C.hist)) return
    M = _mr_readtsv(C.hist, Hh)
    if (rows(M) == 0) return
    nm = ("kind", "file", "context", "op", "orig", "repl", "test", "n", "seconds", "line", "text", "note")
    C.H = J(rows(M), 12, "")
    for (j=1; j<=12; j++) {
        c = selectindex(Hh :== nm[j])
        if (cols(c)) C.H[., j] = M[., c[1]]
    }
}

void _mr_hwrite(struct _mr_cfg scalar C)
{
    string colvector out
    string matrix S
    string scalar s
    real scalar i, j

    S = C.H
    if (rows(S) > 1) S = sort(S, (1, 2, 3, 4, 5, 6, 7))
    out = "# stmutate kill history (mutrun 0.1.6), " + c("current_date") + " " + c("current_time") + ". kind kill: test that killed a mutant with this key, n times (line = where it was last seen); kind time: seconds of the test in the baseline runs; kind verdict: equivalent/tolerated (in test) from a manifest status, for this key and source line text"
    out = out \ ("kind" + char(9) + "file" + char(9) + "context" + char(9) + "op" + char(9) + "orig" + char(9) + "repl" + char(9) + "test" + char(9) + "n" + char(9) + "seconds" + char(9) + "line" + char(9) + "text" + char(9) + "note")
    for (i=1; i<=rows(S); i++) {
        s = S[i, 1]
        for (j=2; j<=12; j++) s = s + char(9) + S[i, j]
        out = out \ s
    }
    _mr_write(C.hist, out)
}

void _mr_hkill(struct _mr_cfg scalar C, string rowvector key, string scalar t, real scalar ln)
{
    real colvector w

    w = J(0, 1, .)
    if (rows(C.H)) {
        w = selectindex((C.H[., 1] :== "kill") :& (C.H[., 2] :== key[1]) :& (C.H[., 3] :== key[2]) :&
            (C.H[., 4] :== key[3]) :& (C.H[., 5] :== key[4]) :& (C.H[., 6] :== key[5]) :& (C.H[., 7] :== t))
    }
    if (length(w)) {
        C.H[w[1], 8] = strofreal(strtoreal(C.H[w[1], 8]) + 1)
        C.H[w[1], 10] = strofreal(ln)
    }
    else C.H = C.H \ ("kill", key, t, "1", "", strofreal(ln), "", "")
}

// test times of the baseline runs (result.txt times=, from global MUT_TIMES)
void _mr_htimes(struct _mr_cfg scalar C, string matrix B)
{
    string rowvector T, tk
    real rowvector S, N, ww
    real colvector w
    string scalar t
    real scalar i, j, p, v

    T = J(1, 0, "")
    S = J(1, 0, .)
    N = J(1, 0, .)
    for (i=1; i<=rows(B); i++) {
        if (B[i, 1] != "survived") continue
        tk = tokens(B[i, 8])
        for (j=1; j<=cols(tk); j++) {
            p = strrpos(tk[j], ":")
            if (p < 2) continue
            t = substr(tk[j], 1, p - 1)
            v = strtoreal(substr(tk[j], p + 1, .))
            if (v >= .) continue
            ww = (cols(T) ? selectindex(T :== t) : J(1, 0, .))
            if (cols(ww)) {
                S[ww[1]] = S[ww[1]] + v
                N[ww[1]] = N[ww[1]] + 1
            }
            else {
                T = T, t
                S = S, v
                N = N, 1
            }
        }
    }
    for (j=1; j<=cols(T); j++) {
        w = J(0, 1, .)
        if (rows(C.H)) w = selectindex((C.H[., 1] :== "time") :& (C.H[., 7] :== T[j]))
        if (length(w)) {
            C.H[w[1], 9] = strtrim(strofreal(S[j] / N[j], "%9.1f"))
            C.H[w[1], 8] = strofreal(strtoreal(C.H[w[1], 8]) + 1)
        }
        else C.H = C.H \ ("time", "", "", "", "", "", T[j], "1", strtrim(strofreal(S[j] / N[j], "%9.1f")), "", "", "")
    }
}

// orders for the mutants to run (C.ord, C.ohow: known / similar / rate)
void _mr_horders(struct _mr_cfg scalar C, real colvector idx)
{
    string colvector T
    string rowvector RT
    real colvector K, kill, sec, w, rate, o
    real scalar i, j, nk, nt, med

    C.ord = J(rows(C.M), 1, "")
    C.ohow = J(rows(C.M), 1, "")
    C.H = J(0, 12, "")
    if (C.hist == "") return
    _mr_hread(C)
    nk = 0
    nt = 0
    if (rows(C.H)) {
        nk = sum(C.H[., 1] :== "kill")
        nt = sum(C.H[., 1] :== "time")
    }
    printf("{txt}kill history: %s (%g kill rows, %g test times)\n", C.hist, nk, nt)
    if (nk == 0) return
    // kills per second of each test that ever killed
    K = (C.H[., 1] :== "kill")
    T = uniqrows(select(C.H[., 7], K))
    kill = J(rows(T), 1, 0)
    sec = J(rows(T), 1, .)
    for (j=1; j<=rows(T); j++) {
        kill[j] = sum(strtoreal(select(C.H[., 8], K :& (C.H[., 7] :== T[j]))))
        w = selectindex((C.H[., 1] :== "time") :& (C.H[., 7] :== T[j]))
        if (length(w)) sec[j] = strtoreal(C.H[w[1], 9])
    }
    // tests without a time: the median time of the others (1 s if none)
    med = 1
    if (nonmissing(sec)) {
        w = sort(select(sec, sec :< .), 1)
        med = w[ceil(length(w) / 2)]
    }
    sec = editmissing(sec, med)
    sec = rowmax((sec, J(rows(sec), 1, 0.5)))
    rate = kill :/ sec
    o = order((-rate, (1::rows(T))), (1, 2))
    RT = T[o]'
    for (i=1; i<=rows(idx); i++) {
        if (C.M[idx[i], C.cop] == "COV") continue
        C.ord[idx[i]] = _mr_order1(C, idx[i], RT, K)
    }
}

string scalar _mr_order1(struct _mr_cfg scalar C, real scalar r, string rowvector RT, real colvector K)
{
    string rowvector key, A, B, out
    string scalar t, s
    real colvector w, d, nn, o
    real scalar ln, j

    ln = strtoreal(C.M[r, C.cline])
    key = _mr_hkey(C, C.M[r, C.cfile], ln, C.M[r, C.cop], C.M[r, C.corig], C.M[r, C.crepl])
    A = J(1, 0, "")
    w = selectindex(K :& (C.H[., 2] :== key[1]) :& (C.H[., 3] :== key[2]) :&
        (C.H[., 4] :== key[3]) :& (C.H[., 5] :== key[4]) :& (C.H[., 6] :== key[5]))
    if (length(w)) {
        nn = strtoreal(C.H[w, 8])
        o = order((-nn, (1::length(w))), (1, 2))
        A = C.H[w[o], 7]'
    }
    // similar: the 5 nearest kill rows of the same file (same context first)
    B = J(1, 0, "")
    w = selectindex(K :& (C.H[., 2] :== key[1]))
    if (length(w)) {
        d = editmissing(abs(strtoreal(C.H[w, 10]) :- ln), 1e9) + 1e6 :* (C.H[w, 3] :!= key[2])
        o = order((d, (1::length(w))), (1, 2))
        for (j=1; j<=min((5, length(w))); j++) {
            t = C.H[w[o[j]], 7]
            if (!anyof(A, t) & !anyof(B, t) & cols(B) < 2) B = B, t
        }
    }
    C.ohow[r] = (cols(A) ? "known" : (cols(B) ? "similar" : "rate"))
    out = A
    for (j=1; j<=cols(B); j++) out = out, B[j]
    for (j=1; j<=cols(RT); j++) if (!anyof(out, RT[j])) out = out, RT[j]
    s = ""
    for (j=1; j<=cols(out); j++) s = s + (j > 1 ? " " : "") + out[j]
    return(s)
}

// after the run: add the kills and the baseline test times, report the hits
void _mr_hafter(struct _mr_cfg scalar C, real colvector idx, string matrix R, string matrix B)
{
    string rowvector f, key
    real scalar i, j, r, ln, nkn, nsi, nra, nord, nhit, vk, ndrop

    nkn = 0; nsi = 0; nra = 0; nord = 0; nhit = 0; ndrop = 0
    for (i=1; i<=rows(idx); i++) {
        r = idx[i]
        if (C.ohow[r] == "known") nkn++
        if (C.ohow[r] == "similar") nsi++
        if (C.ohow[r] == "rate") nra++
        if (C.M[r, C.cop] == "COV") continue
        if (substr(R[i, 1], 1, 6) != "killed" | R[i, 1] == "killed-timeout") continue
        f = tokens(R[i, 3])
        if (cols(f) == 0) continue
        if (C.ord[r] != "") {
            nord++
            if (tokens(C.ord[r])[1] == f[1]) nhit++
        }
        ln = strtoreal(C.M[r, C.cline])
        key = _mr_hkey(C, C.M[r, C.cfile], ln, C.M[r, C.cop], C.M[r, C.corig], C.M[r, C.crepl])
        for (j=1; j<=cols(f); j++) _mr_hkill(C, key, f[j], ln)
        // a verdict proved wrong: the mutant was killed
        vk = _mr_hvfind(C, key, _mr_htext(C, C.M[r, C.cfile], ln))
        if (vk) {
            printf("{txt}  verdict dropped from the history: id %s (%s line %s %s) was killed\n", strtrim(C.M[r, C.cid]), C.M[r, C.cfile], C.M[r, C.cline], C.M[r, C.cop])
            C.H = select(C.H, (1::rows(C.H)) :!= vk)
            ndrop++
        }
    }
    _mr_htimes(C, B)
    _mr_hwrite(C)
    printf("\n{txt}Kill history: test order from the history for %g mutants (%g known, %g by similar mutants, %g by kill rate only);\n", nkn + nsi + nra, nkn, nsi, nra)
    printf("{txt}  the first test of the order killed %g of the %g killed mutants that had an order.\n", nhit, nord)
    printf("{txt}  Updated: %s (%g rows)\n", C.hist, rows(C.H))
    st_local("mro_h_known", strofreal(nkn))
    st_local("mro_h_similar", strofreal(nsi))
    st_local("mro_h_rateonly", strofreal(nra))
    st_local("mro_h_ordered", strofreal(nord))
    st_local("mro_h_hit", strofreal(nhit))
    st_local("mro_h_verdicts_dropped", strofreal(ndrop))
}

// ---- verdicts (0.1.6) ---------------------------------------------------------
// A manifest row marked equivalent or tolerated (by hand; not a mutgen rule row)
// becomes a verdict row of the history: key + the source line text (spaces
// collapsed). With history(), mutrun learns the verdicts of the manifest it
// runs, and a row without a status whose key and line text match a verdict
// is not run (listed as "known equivalent"). A verdict whose mutant is killed
// later (status cleared, run anyway) is dropped from the history.

// source line text (tabs as spaces, spaces collapsed, trimmed)
string scalar _mr_htext(struct _mr_cfg scalar C, string scalar file, real scalar ln)
{
    string scalar p
    string colvector L

    p = _mr_abs(file, C.dir)
    if (!asarray_contains(C.linc, p)) {
        if (fileexists(p)) asarray(C.linc, p, _mr_lines(p))
        else asarray(C.linc, p, J(0, 1, ""))
    }
    L = asarray(C.linc, p)
    if (ln >= . | ln < 1 | ln > rows(L)) return("")
    return(strtrim(stritrim(subinstr(L[ln], char(9), " ", .))))
}

// row of the verdict for key + text (0 = none)
real scalar _mr_hvfind(struct _mr_cfg scalar C, string rowvector key, string scalar txt)
{
    real colvector w

    if (rows(C.H) == 0) return(0)
    w = selectindex((C.H[., 1] :== "verdict") :& (C.H[., 2] :== key[1]) :& (C.H[., 3] :== key[2]) :&
        (C.H[., 4] :== key[3]) :& (C.H[., 5] :== key[4]) :& (C.H[., 6] :== key[5]) :& (C.H[., 11] :== txt))
    return(length(w) ? w[1] : 0)
}

// learn the verdicts of a manifest (M with header H): returns the number of
// rows learned (new or changed); rows whose orig is not on their line skipped
real scalar _mr_hvlearn(struct _mr_cfg scalar C, string matrix M, string rowvector H)
{
    string rowvector key
    string scalar st, nt, txt
    real scalar i, k, ln, nl, cf, cl, co, cor, cre, cs, cn

    cf = _mr_col(H, "file", 0)
    cl = _mr_col(H, "line", 0)
    co = _mr_col(H, "op", 0)
    cor = _mr_col(H, "orig", 0)
    cre = _mr_col(H, "repl", 0)
    cs = _mr_col(H, "status", 0)
    cn = _mr_col(H, "note", 0)
    if (!(cf & cl & co & cor & cre & cs)) return(0)
    nl = 0
    for (i=1; i<=rows(M); i++) {
        st = strlower(strtrim(M[i, cs]))
        if (st != "equivalent" & st != "tolerated") continue
        if (M[i, co] == "COV") continue
        nt = (cn ? strtrim(_mr_tsvfield(M[i, cn])) : "")
        // mutgen's rule rows come back by themselves
        if (substr(nt, 1, 5) == "rule ") continue
        ln = strtoreal(M[i, cl])
        txt = _mr_htext(C, M[i, cf], ln)
        if (txt == "" | strpos(txt, strtrim(stritrim(subinstr(M[i, cor], char(9), " ", .)))) == 0) continue
        key = _mr_hkey(C, M[i, cf], ln, M[i, co], M[i, cor], M[i, cre])
        k = _mr_hvfind(C, key, txt)
        if (k) {
            if (C.H[k, 7] == st & C.H[k, 12] == nt) continue
            C.H[k, 7] = st
            C.H[k, 12] = nt
            C.H[k, 10] = strofreal(ln)
        }
        else C.H = C.H \ ("verdict", key, st, "1", "", strofreal(ln), txt, nt)
        nl++
    }
    return(nl)
}

// learn(): add the kills of an earlier results file (no run). The results
// must be against the source now in dir(): rows whose orig is not on their
// line there are skipped.
void _mr_learn()
{
    struct _mr_cfg scalar C
    string matrix M
    string rowvector Hh, f, key
    string colvector L
    string scalar p, st
    real scalar i, j, ln, nl, nsk
    real scalar cfile, cline, cop, corig, crepl, cstat, cfail
    transmorphic scalar LC

    C.dir = st_local("dir")
    C.hist = st_local("history")
    C.ctxc = asarray_create()
    C.linc = asarray_create()
    LC = asarray_create()
    _mr_hread(C)
    M = _mr_readtsv(st_local("learn"), Hh)
    st_local("mro_vlearned", "0")
    // a manifest (status and note, no fails column): learn its verdicts
    if (!_mr_col(Hh, "fails", 0) & _mr_col(Hh, "status", 0) & _mr_col(Hh, "note", 0)) {
        nl = _mr_hvlearn(C, M, Hh)
        _mr_hwrite(C)
        printf("{txt}learn: %g equivalent/tolerated verdicts of the manifest %s added to %s (%g rows now)\n", nl, st_local("learn"), C.hist, rows(C.H))
        st_local("mro_vlearned", strofreal(nl))
        st_local("mro_learned", "0")
        st_local("mro_lskipped", "0")
        st_local("mro_hrows", strofreal(rows(C.H)))
        return
    }
    cfile = _mr_col(Hh, "file", 1)
    cline = _mr_col(Hh, "line", 1)
    cop = _mr_col(Hh, "op", 1)
    corig = _mr_col(Hh, "orig", 1)
    crepl = _mr_col(Hh, "repl", 1)
    cstat = _mr_col(Hh, "status", 1)
    cfail = _mr_col(Hh, "fails", 1)
    nl = 0
    nsk = 0
    for (i=1; i<=rows(M); i++) {
        st = strtrim(M[i, cstat])
        if (substr(st, 1, 6) != "killed" | st == "killed-timeout" | M[i, cop] == "COV") continue
        f = tokens(M[i, cfail])
        if (cols(f) == 0) continue
        p = _mr_abs(M[i, cfile], C.dir)
        if (!asarray_contains(LC, p)) asarray(LC, p, (fileexists(p) ? _mr_lines(p) : J(0, 1, "")))
        L = asarray(LC, p)
        ln = strtoreal(M[i, cline])
        if (ln >= . | ln < 1 | ln > rows(L)) {
            nsk++
            continue
        }
        if (strpos(L[ln], strtrim(M[i, corig])) == 0) {
            nsk++
            continue
        }
        key = _mr_hkey(C, M[i, cfile], ln, M[i, cop], M[i, corig], M[i, crepl])
        for (j=1; j<=cols(f); j++) _mr_hkill(C, key, f[j], ln)
        nl++
    }
    _mr_hwrite(C)
    printf("{txt}learn: %g killed mutants of %s added to %s (%g rows now)\n", nl, st_local("learn"), C.hist, rows(C.H))
    if (nsk) printf("{txt}  %g killed mutants skipped: their line does not match the source in %s (results of an older version?)\n", nsk, C.dir)
    st_local("mro_learned", strofreal(nl))
    st_local("mro_lskipped", strofreal(nsk))
    st_local("mro_hrows", strofreal(rows(C.H)))
}

void _mr_run()
{
    struct _mr_cfg scalar C
    string matrix B, R, S, R2
    string rowvector H, SH, onl, ops
    string colvector jid, out, st
    string scalar surv, statcol, s, g, line, survlist, unrlist
    real colvector sel, idx, pq, tr
    real scalar i, k, n, nobase, tbase, tlimit, tmult, tmin, tbmax, csurv, cid2
    real scalar nk, nka, nke, nku, nkt, ns, nsb, nbp, nnr, nskip, ncr, ncu, snt, tkt
    real scalar score, ashare, iscov, jused, ntr, ntu
    string scalar rates, vlist
    string rowvector hk
    real scalar nvl, nvs, ln, j

    C.dir = st_local("dir")
    C.xdirs = _mr_split(st_local("xdirs"), "|")'
    C.xdirs = select(C.xdirs, C.xdirs :!= "")
    C.jobs = strtoreal(st_local("jobs"))
    C.pollms = strtoreal(st_local("poll"))
    C.procs = strtoreal(st_local("processors"))
    C.adapt = (st_local("mr_adapt") == "1")
    // 0.1.9: floor of 2 jobs where there are 8+ logical processors (the
    // stpaf run stepped down to 1 on a ~18% other-programs baseline)
    C.jmin = 1
    C.ndown = 0
    C.pj = .
    C.expt = .
    C.ldhi = .
    C.pjhi = .
    C.top = ""
    C.jmax = strtoreal(st_local("maxjobs"))
    C.window = strtoreal(st_local("window"))
    C.lvlsec = J(max((C.jmax, C.jobs)), 1, 0)
    C.lvldone = J(max((C.jmax, C.jobs)), 1, 0)
    C.nchange = 0
    if (C.adapt) {
        C.ncl = strtoreal(st_local("mr_cpus"))
        if (C.ncl < . & C.ncl >= 8 & C.jmax >= 2) C.jmin = 2
    }
    // logical processors (for the share of the batch Statas in the load)
    C.meas = 0
    C.ncl = strtoreal(st_local("mr_cpus"))
    if (C.ncl >= . | C.ncl < 1) C.ncl = strtoreal(st_local("ncpu"))
    if (C.ncl >= . | C.ncl < 1) C.ncl = 1
    C.partial = ""
    C.cpulog = st_local("cpulog")
    C.tc0 = .
    if (C.cpulog != "") {
        if (fileexists(C.cpulog)) unlink(C.cpulog)
        _mr_cpurow(C, ("# mutrun 0.1.12 CPU log, " + c("current_date") + " " + c("current_time") + "; manifest " + st_local("using") + "; " + strofreal(C.ncl) + " logical processors, processors(" + strofreal(C.procs) + ") per job; cpu = system load 0-1 (all programs), -1 = not reported"))
        _mr_cpurow(C, "event" + char(9) + "job" + char(9) + "what" + char(9) + "t" + char(9) + "age" + char(9) + "jobs" + char(9) + "nrun" + char(9) + "cpu" + char(9) + "cpu_smooth" + char(9) + "batch" + char(9) + "batch_smooth" + char(9) + "other" + char(9) + "expected" + char(9) + "src" + char(9) + "top_other_procs")
    }
    C.hist = st_local("history")
    C.ctxc = asarray_create()
    C.mlib = st_local("mlib")
    C.matafiles = tokens(st_local("matafiles"))
    tmult = strtoreal(st_local("timeout"))
    tmin = strtoreal(st_local("mintimeout"))
    tbmax = strtoreal(st_local("basetimeout"))
    nobase = (st_local("baseline") == "nobaseline")

    // ---- manifest ------------------------------------------------------
    C.M = _mr_readtsv(st_local("using"), H)
    C.cid = _mr_col(H, "id", 1)
    C.cfile = _mr_col(H, "file", 1)
    C.cline = _mr_col(H, "line", 1)
    C.ccol = _mr_col(H, "col", 1)
    C.clen = _mr_col(H, "len", 1)
    C.cop = _mr_col(H, "op", 1)
    C.corig = _mr_col(H, "orig", 1)
    C.crepl = _mr_col(H, "repl", 1)
    k = _mr_col(H, "status", 0)
    n = rows(C.M)
    if (n == 0) {
        errprintf("mutrun: the manifest has no mutants\n")
        exit(459)
    }
    sel = J(n, 1, 1)
    nskip = 0
    if (k) {
        for (i=1; i<=n; i++) {
            statcol = strlower(strtrim(C.M[i, k]))
            if (anyof(("equivalent", "skip", "tolerated", "dead"), statcol)) {
                sel[i] = 0
                nskip++
            }
        }
    }
    onl = tokens(st_local("only"))
    if (cols(onl)) {
        for (i=1; i<=n; i++) if (!anyof(onl, strtrim(C.M[i, C.cid]))) sel[i] = 0
    }
    surv = st_local("survivors")
    if (surv != "") {
        S = _mr_readtsv(surv, SH)
        csurv = _mr_col(SH, "status", 1)
        cid2 = _mr_col(SH, "id", 1)
        st = J(0, 1, "")
        for (i=1; i<=rows(S); i++) {
            // a timeout is not a confirmed kill: rerun it too (0.1.3)
            if (anyof(("survived", "unreached", "killed-timeout"), S[i, csurv])) st = st \ strtrim(S[i, cid2])
        }
        for (i=1; i<=n; i++) if (!anyof(st, strtrim(C.M[i, C.cid]))) sel[i] = 0
        printf("{txt}survivors (incl. timeouts) of %s: %g\n", surv, rows(st))
    }
    // verdicts of the kill history (0.1.6): learn the manifest's, then skip
    // rows without a status that match one (not with only(): run as asked)
    C.linc = asarray_create()
    nvl = 0
    nvs = 0
    vlist = ""
    if (C.hist != "") {
        _mr_hread(C)
        nvl = _mr_hvlearn(C, C.M, H)
        for (i=1; i<=n; i++) {
            if (!sel[i] | cols(onl)) continue
            if (k) {
                if (strtrim(C.M[i, k]) != "") continue
            }
            if (C.M[i, C.cop] == "COV") continue
            ln = strtoreal(C.M[i, C.cline])
            hk = _mr_hkey(C, C.M[i, C.cfile], ln, C.M[i, C.cop], C.M[i, C.corig], C.M[i, C.crepl])
            j = _mr_hvfind(C, hk, _mr_htext(C, C.M[i, C.cfile], ln))
            if (j) {
                sel[i] = 0
                nvs++
                vlist = vlist + " " + strtrim(C.M[i, C.cid])
                if (nvs <= 10) printf("{txt}  known %s (history), not run: id %s %s line %s %s: %s\n", C.H[j, 7], strtrim(C.M[i, C.cid]), C.M[i, C.cfile], C.M[i, C.cline], C.M[i, C.cop], C.H[j, 12])
            }
        }
        if (nvs > 10) printf("{txt}  ... %g more\n", nvs - 10)
        if (nvl) _mr_hwrite(C)
        printf("{txt}kill history verdicts: %g learned from this manifest, %g mutants not run as known equivalent/tolerated\n", nvl, nvs)
    }
    st_local("mro_h_verdicts_learned", strofreal(nvl))
    st_local("mro_h_verdict_skipped", strofreal(nvs))
    st_local("mro_h_verdicts_dropped", "0")
    st_local("mro_verdict_ids", strtrim(vlist))
    idx = selectindex(sel)
    if (length(idx) == 0) idx = J(0, 1, .)
    printf("{txt}%g mutants in the manifest, %g to run, %g marked equivalent/skip/tolerated/dead, %g known equivalent/tolerated by the history\n", n, rows(idx), nskip, nvs)
    if (rows(idx) == 0) {
        errprintf("mutrun: nothing to run\n")
        exit(459)
    }
    _mr_horders(C, idx)

    // ---- folders and launcher settings ---------------------------------
    C.root = _mr_newroot(st_local("root"))
    st_local("root", C.root)
    if (_mkdir(C.root)) {
        errprintf("mutrun: cannot create %s\n", C.root)
        exit(693)
    }
    C.wrap = C.root + "/mutrun_wrap.do"
    _mr_write(C.wrap, _mr_lines(st_local("wrapsrc")))
    st_local("mr_exe", st_local("exe"))
    st_local("mr_flag", st_local("flag"))
    st_local("mr_wrap", C.wrap)
    st_local("mr_dev", C.dir)
    st_local("mr_test", st_local("test"))
    st_local("mr_failg", st_local("failglobal"))
    st_local("mr_mlib", C.mlib)
    st_local("mr_tier", st_local("tier"))
    st_local("mr_hidden", "0")
    if (st_local("hide") != "") {
        // Windows: /i suppresses the Stata icon in the taskbar (documented
        // in [GSW] B for current Stata; older versions may not know it, then
        // the first job gives no result and mutrun goes on without it)
        st_local("mr_hidden", "1")
        st_local("mr_flag", st_local("flag") + " /i")
    }

    // ---- baseline: the unmutated code must pass twice ------------------
    tbase = .
    B = J(0, 8, "")
    if (!nobase) {
        printf("\n{txt}Baseline: the unmutated code, twice, in two fresh batch runs\n")
        C.tbjobs = 0
        B = _mr_sched(C, ("base1" \ "base2"), (0 \ 0), tbmax)
        for (i=1; i<=2; i++) {
            if (B[i, 1] != "survived") {
                errprintf("mutrun: baseline run %g did not pass (%s; fails: %s; rc %s)\n", i, B[i, 1], B[i, 3], B[i, 7])
                errprintf("Fix the tests or the environment first; mutants are only meaningful against a clean baseline.\n")
                if (st_local("hide") != "" && B[i, 1] == "noresult") errprintf("(with hide: this Stata may not support the /i switch; try nohide)\n")
                _mr_tail(C.root + "/base" + strofreal(i) + "/mutrun_wrap.log", 40)
                _mr_tail(C.root + "/base" + strofreal(i) + "/launcher_out.txt", 10)
                exit(459)
            }
        }
        tbase = max(strtoreal(B[., 2]))
        tlimit = max((tmin, ceil(tmult * tbase)))
        // both baseline runs ran at the same time when jobs >= 2
        C.tbjobs = min((2, C.jobs))
        printf("{txt}Baseline passed twice (%g at a time); slowest %g s -> time limit per mutant %g s,\n", C.tbjobs, tbase, tlimit)
        printf("{txt}  scaled up when more than %g mutants run at once (jobs/%g x the limit)\n", C.tbjobs, C.tbjobs)
    }
    else {
        tlimit = tmin
        printf("{txt}No baseline (nobaseline); time limit per mutant %g s\n", tlimit)
    }

    // ---- mutants ---------------------------------------------------------
    printf("\n{txt}Mutants: %g, %g at a time\n", rows(idx), C.jobs)
    C.partial = regexr(st_local("saving"), "\.tsv$", "") + "_partial.tsv"
    C.phead = "# mutrun 0.1.12 partial results (stopped run), " + c("current_date") + " " + c("current_time") + "; manifest " + st_local("using")
    if (fileexists(C.partial)) unlink(C.partial)
    printf("{txt}(each result is also written to %s while the run lasts)\n", C.partial)
    jid = J(rows(idx), 1, "")
    for (i=1; i<=rows(idx); i++) jid[i] = "m" + strtrim(C.M[idx[i], C.cid])
    // slow first (0.1.5): with a kill history, mutants without a known
    // killer (likely survivors, full suite) start first and the known quick
    // kills last, so they fill the slots at the end instead of leaving them
    // idle behind a long survivor. Results stay in manifest order.
    if (C.hist != "") {
        pq = J(rows(idx), 1, 0)
        for (i=1; i<=rows(idx); i++) {
            if (C.ohow[idx[i]] == "known") pq[i] = 2
            else if (C.ohow[idx[i]] == "similar") pq[i] = 1
        }
        pq = order((pq, (1::rows(idx))), (1, 2))
        printf("{txt}queue: %g mutants without a known killer first, %g known last\n", sum(C.ohow[idx] :!= "known"), sum(C.ohow[idx] :== "known"))
        R = J(rows(idx), 8, "")
        R[pq, .] = _mr_sched(C, jid[pq], idx[pq], tlimit)
    }
    else R = _mr_sched(C, jid, idx, tlimit)
    rates = ""
    jused = 0
    if (C.adapt) {
        printf("\n{txt}Jobs (adaptive, %g change(s)): time and mutants done per jobs level\n", C.nchange)
        for (i=1; i<=rows(C.lvlsec); i++) {
            if (C.lvlsec[i] <= 0) continue
            jused = i
            printf("{txt}  jobs %2.0f: %6.0f s, %4.0f done, %5.2f per minute\n", i, C.lvlsec[i], C.lvldone[i], 60 * C.lvldone[i] / C.lvlsec[i])
            rates = rates + " " + strofreal(i) + ":" + strofreal(round(60 * C.lvldone[i] / C.lvlsec[i], 0.01))
        }
    }
    st_local("mro_rates", strtrim(rates))
    st_local("mro_jobs_final", strofreal(C.jobs))
    st_local("mro_jobs_max", strofreal(max((jused, C.jobs))))

    // ---- timeout rerun (0.1.12, R5) --------------------------------------
    // A mutant that hits the time limit is not yet a kill: when other programs
    // load the machine, an honest mutant can exceed the limit. Each
    // killed-timeout is run once more, alone (one batch Stata at a time, the
    // unscaled limit). Still a timeout: confirmed, stays killed-timeout. Any
    // other result replaces the timeout (killed-assert, survived, ...).
    ntr = 0
    ntu = 0
    tr = selectindex(R[., 1] :== "killed-timeout")
    if (length(tr)) {
        ntr = length(tr)
        printf("\n{txt}Timeouts: %g mutant(s) hit the time limit (%g s). Rerunning each once, alone (jobs(1)), to confirm.\n", ntr, tlimit)
        for (i=1; i<=ntr; i++) {
            s = C.root + "/" + jid[tr[i]] + "/result.txt"
            if (fileexists(s)) unlink(s)
        }
        C.jobs = 1
        C.adapt = 0
        R2 = _mr_sched(C, jid[tr], idx[tr], tlimit)
        for (i=1; i<=ntr; i++) {
            k = tr[i]
            if (R2[i, 1] == "killed-timeout") {
                R[k, 5] = "timeout confirmed by a rerun at jobs(1)"
            }
            else {
                ntu++
                R[k, .] = R2[i, .]
                R[k, 5] = "first run: timeout; rerun at jobs(1): " + R2[i, 1]
            }
        }
        printf("{txt}Timeout rerun: %g confirmed, %g not confirmed (they finished within the limit when run alone).\n", ntr - ntu, ntu)
    }
    st_local("mro_timeout_rerun", strofreal(ntr))
    st_local("mro_timeout_unconfirmed", strofreal(ntu))

    // ---- score -----------------------------------------------------------
    nk = 0; nka = 0; nke = 0; nku = 0; nkt = 0; ns = 0
    nsb = 0; nbp = 0; nnr = 0; ncr = 0; ncu = 0
    survlist = ""
    unrlist = ""
    out = "id" + char(9) + "file" + char(9) + "line" + char(9) + "op" + char(9) + "orig" + char(9) + "repl" + char(9) + "status" + char(9) + "seconds" + char(9) + "fails" + char(9) + "rcs" + char(9) + "detail"
    out = ("# mutrun 0.1.12 results, " + c("current_date") + " " + c("current_time") + "; manifest " + st_local("using") + "; time limit " + strofreal(tlimit) + " s") \ out
    for (i=1; i<=rows(idx); i++) {
        k = idx[i]
        iscov = (C.M[k, C.cop] == "COV")
        s = R[i, 1]
        if (iscov) {
            if (substr(s, 1, 6) == "killed") s = "reached"
            if (s == "survived") s = "unreached"
            R[i, 1] = s
        }
        if (s == "reached") ncr++
        if (s == "unreached") {
            ncu++
            unrlist = unrlist + " " + strtrim(C.M[k, C.cid])
        }
        if (!iscov) {
            if (substr(s, 1, 6) == "killed") nk++
            if (s == "killed-assert") nka++
            if (s == "killed-error") nke++
            if (s == "killed-unknown") nku++
            if (s == "killed-timeout") nkt++
            if (s == "survived") {
                ns++
                survlist = survlist + " " + strtrim(C.M[k, C.cid])
            }
        }
        if (s == "stillborn") nsb++
        if (s == "badpatch") nbp++
        if (s == "noresult") nnr++
        line = strtrim(C.M[k, C.cid]) + char(9) + C.M[k, C.cfile] + char(9) + C.M[k, C.cline] + char(9) + C.M[k, C.cop] + char(9) + _mr_tsvfield(C.M[k, C.corig]) + char(9) + _mr_tsvfield(C.M[k, C.crepl]) + char(9) + s + char(9) + R[i, 2] + char(9) + _mr_tsvfield(R[i, 3]) + char(9) + _mr_tsvfield(R[i, 4]) + char(9) + _mr_tsvfield(R[i, 5])
        out = out \ line
    }
    _mr_write(st_local("saving"), out)
    if (C.partial != "") if (fileexists(C.partial)) unlink(C.partial)
    if (C.hist != "") _mr_hafter(C, idx, R, B)

    score = (nk + ns > 0 ? 100 * nk / (nk + ns) : .)
    // score without timeouts (a timeout is not a confirmed kill)
    tkt = nkt
    snt = (nk - nkt + ns > 0 ? 100 * (nk - nkt) / (nk - nkt + ns) : .)
    ashare = (nk > 0 ? 100 * nka / nk : .)

    // ---- summary by operator --------------------------------------------
    ops = J(1, 0, "")
    for (i=1; i<=rows(idx); i++) {
        g = C.M[idx[i], C.cop]
        if (strupper(substr(g, 1, 2)) == "AI") g = "AI"
        if (!anyof(ops, g)) ops = ops, g
    }
    ops = sort(ops', 1)'
    printf("\n{txt}{hline 72}\n")
    printf("{txt}%-6s %6s %8s %8s %8s %8s %9s %10s\n", "op", "n", "killed", "assert", "error", "timeout", "survived", "stillborn")
    printf("{txt}{hline 72}\n")
    for (k=1; k<=cols(ops); k++) {
        nka = 0; nke = 0; nkt = 0; ns = 0; nsb = 0; n = 0
        for (i=1; i<=rows(idx); i++) {
            g = C.M[idx[i], C.cop]
            if (strupper(substr(g, 1, 2)) == "AI") g = "AI"
            if (g != ops[k]) continue
            n++
            s = R[i, 1]
            if (s == "killed-assert") nka++
            if (s == "killed-error" | s == "killed-unknown") nke++
            if (s == "killed-timeout") nkt++
            if (s == "survived" | s == "unreached") ns++
            if (s == "stillborn") nsb++
        }
        if (ops[k] == "COV") {
            printf("{txt}%-6s %6.0g %8s %8s %8s %8s %9s %10.0g   (reached %g, unreached %g)\n", ops[k], n, "", "", "", "", "", nsb, ncr, ncu)
        }
        else {
            printf("{txt}%-6s %6.0g %8.0g %8.0g %8.0g %8.0g %9.0g %10.0g\n", ops[k], n, nka + nke + nkt, nka, nke, nkt, ns, nsb)
        }
    }
    printf("{txt}{hline 72}\n")
    if (score < .) printf("{txt}Mutation score: {res}%5.1f%%{txt} killed (excluding COV probes, stillborn and not-applied mutants)\n", score)
    if (tkt) printf("{txt}Timeouts: %g confirmed by a rerun at jobs(1) (time limit %g s); score without them: %5.1f%%.\n", tkt, tlimit, snt)
    if (ntu) printf("{txt}%g more timed out in the first run but not when rerun alone: counted by their rerun result.\n", ntu)
    if (ashare < .) printf("{txt}Assertion share: {res}%5.1f%%{txt} of the kills came from a failed assertion (rc 9)\n", ashare)
    if (nbp) printf("{err}%g mutants could not be applied (source changed?): rerun mutgen\n", nbp)
    if (nnr) printf("{err}%g mutants gave no result (Stata did not start or did not finish the wrapper)\n", nnr)

    if (survlist != "") {
        printf("\n{txt}Survivors (classify each: test gap, equivalent, dead code or tolerated):\n")
        for (i=1; i<=rows(idx); i++) {
            k = idx[i]
            if (R[i, 1] != "survived") continue
            printf("{txt}  %5s  %s:%s  %-4s  {res}%s{txt}  ->  {res}%s\n", strtrim(C.M[k, C.cid]), C.M[k, C.cfile], C.M[k, C.cline], C.M[k, C.cop], C.M[k, C.corig], C.M[k, C.crepl])
        }
    }
    if (unrlist != "") {
        printf("\n{txt}Blocks no test reaches (COV probes that survived):\n")
        for (i=1; i<=rows(idx); i++) {
            k = idx[i]
            if (R[i, 1] != "unreached") continue
            printf("{txt}  %5s  %s:%s\n", strtrim(C.M[k, C.cid]), C.M[k, C.cfile], C.M[k, C.cline])
        }
    }
    printf("\n{txt}Results written to %s\n", st_local("saving"))

    // ---- back to mutrun --------------------------------------------------
    nka = 0; nke = 0; nku = 0; nkt = 0; ns = 0
    for (i=1; i<=rows(idx); i++) {
        s = R[i, 1]
        if (s == "killed-assert") nka++
        if (s == "killed-error") nke++
        if (s == "killed-unknown") nku++
        if (s == "killed-timeout") nkt++
        if (s == "survived") ns++
    }
    nk = nka + nke + nku + nkt
    st_local("mro_n", strofreal(rows(idx)))
    st_local("mro_killed", strofreal(nk))
    st_local("mro_killed_assert", strofreal(nka))
    st_local("mro_killed_error", strofreal(nke))
    st_local("mro_killed_unknown", strofreal(nku))
    st_local("mro_killed_timeout", strofreal(nkt))
    st_local("mro_survived", strofreal(ns))
    st_local("mro_stillborn", strofreal(nsb))
    st_local("mro_badpatch", strofreal(nbp))
    st_local("mro_noresult", strofreal(nnr))
    st_local("mro_skipped", strofreal(nskip))
    st_local("mro_cov_reached", strofreal(ncr))
    st_local("mro_cov_unreached", strofreal(ncu))
    st_local("mro_base_sec", strofreal(tbase))
    st_local("mro_timeout_sec", strofreal(tlimit))
    st_local("mro_hidden", st_local("mr_hidden"))
    st_local("mro_score", strofreal(score))
    st_local("mro_score_nt", strofreal(snt))
    st_local("mro_assert_share", strofreal(ashare))
    st_local("mro_survivors", strtrim(survlist))
    st_local("mro_unreached", strtrim(unrlist))
}

end
