*! version 0.1.5  10dec2026
*! mutgen: write a mutation manifest for the source files of a Stata/Mata
*!         command; optionally (lint16, lintonly) lint them for features
*!         newer than Stata 16 (stmutate itself must run on Stata 16; the
*!         command under test need not, Barna 2026-12-06)
*!         (stmutate package; the mutants are run by mutrun)

program define mutgen, rclass
    version 16
    syntax anything(name=files id="source files") [,                      ///
        SAVing(string) DIR(string) REPLACE MAX(integer 150)                ///
        SEED(integer 20261206) OPerators(string) STATS(string) noCOV       ///
        LINTonly LINT16 LINTfile(string) TESTlint(string) noEQuiv ]

    di as txt "mutgen 0.1.5 (stmutate)"
    * Stata 16 lint of the source files only on request (lint16 or lintonly)
    local mg_l16 = ("`lint16'`lintonly'" != "")

    if "`lintonly'" == "" & `"`saving'"' == "" {
        di as err "saving() is required unless lintonly is specified"
        exit 198
    }
    if `max' < 1 | `max' > 999 {
        di as err "max() must be between 1 and 999 (ids 1000 and up are kept for AI-proposed mutants)"
        exit 198
    }
    if `"`dir'"' == "" local dir `"`c(pwd)'"'
    mata: st_local("dir", _mg_abs(st_local("dir"), st_global("c(pwd)")))

    * ---- expand the file list (wildcards allowed, relative to dir) --------
    local flist ""
    local nf 0
    foreach f of local files {
        if strpos(`"`f'"', "*") | strpos(`"`f'"', "?") {
            local hits : dir `"`dir'"' files `"`f'"'
            foreach h of local hits {
                local flist `"`flist'|`h'"'
                local ++nf
            }
        }
        else {
            * relative to dir(), or an absolute path (a file in another
            * folder, e.g. a helper ado; mutrun needs that folder in dirs())
            mata: st_local("fabs", _mg_abs(st_local("f"), st_local("dir")))
            confirm file `"`fabs'"'
            local flist `"`flist'|`f'"'
            local ++nf
        }
    }
    if `nf' == 0 {
        di as err "no source files found"
        exit 601
    }
    foreach x in lintfile testlint stats {
        if `"``x''"' != "" {
            mata: st_local("`x'", _mg_abs(st_local("`x'"), st_global("c(pwd)")))
            confirm file `"``x''"'
        }
    }
    if `"`saving'"' != "" {
        mata: st_local("saving", _mg_abs(st_local("saving"), st_local("dir")))
        capture confirm file `"`saving'"'
        if !_rc & "`replace'" == "" {
            di as err `"`saving' already exists; use replace (statuses, notes and AI rows in it are kept)"'
            exit 602
        }
    }
    local operators = strupper(`"`operators'"')

    mata: _mg_run()

    return scalar n_files   = `mgo_nfiles'
    return scalar n_cand    = `mgo_ncand'
    return scalar n         = `mgo_n'
    return scalar n_cov     = `mgo_ncov'
    return scalar n_ai      = `mgo_nai'
    return scalar n_lint    = `mgo_nlint'
    return scalar n_testlint = `mgo_ntlint'
    return scalar n_equiv   = `mgo_nequiv'
    return scalar max_eff   = `mgo_maxeff'
    return local  saving `"`saving'"'
end


* ============================================================================
* Mata. Inside an ado-file, Mata lines get macro expansion, so the code below
* never writes a backtick or a dollar sign literally (char(96), char(36)), and
* never writes the two characters that open or close a block comment.
* Scalar conditions use && and || (Mata's & and | do not short-circuit).
* ============================================================================
mata:

string scalar _mg_B()
{
    return(char(96))
}

string scalar _mg_A()
{
    return(char(39))
}

string scalar _mg_Q()
{
    return(char(34))
}

string rowvector _mg_split(string scalar s, string scalar sep)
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

string scalar _mg_abs(string scalar p0, string scalar base0)
{
    string scalar p, base

    p = subinstr(strtrim(p0), char(92), "/", .)
    base = subinstr(strtrim(base0), char(92), "/", .)
    while (strlen(base) > 1 && substr(base, -1, 1) == "/") {
        if (strlen(base) == 3 && substr(base, 2, 1) == ":") break
        base = substr(base, 1, strlen(base) - 1)
    }
    if (p == "" || p == ".") return(base)
    if (substr(p, 1, 2) == "./") p = substr(p, 3, .)
    if (!(substr(p, 1, 1) == "/" || substr(p, 2, 1) == ":" || substr(p, 1, 1) == "~")) {
        p = base + "/" + p
    }
    return(p)
}

// lines of a file: CR removed, BOM removed, tabs as spaces (same byte length)
string colvector _mg_lines(string scalar path)
{
    string colvector L

    L = cat(path)
    if (rows(L) == 0) return(L)
    L = subinstr(L, char(13), "", .)
    L = subinstr(L, char(9), " ", .)
    if (substr(L[1], 1, 3) == char(239) + char(187) + char(191)) L[1] = substr(L[1], 4, .)
    return(L)
}

void _mg_write(string scalar path, string colvector L)
{
    real scalar fh, i

    if (fileexists(path)) unlink(path)
    fh = fopen(path, "w")
    for (i=1; i<=rows(L); i++) fput(fh, L[i])
    fclose(fh)
}

real scalar _mg_endscont(string scalar s)
{
    string scalar t
    real scalar n

    t = strrtrim(s)
    n = strlen(t)
    if (n < 3) return(0)
    if (substr(t, n-2, 3) != "///") return(0)
    if (n == 3) return(1)
    return(substr(t, n-3, 1) == " ")
}

// one code per byte of s: c code, s string, m macro reference, x comment.
// bc = block-comment depth, carried across lines (changed in place)
string scalar _mg_mask(string scalar s, real scalar bc, real scalar mm)
{
    real scalar n, i, j, d
    string scalar M, ch, c2, Q, B, A, CB, CE

    Q = _mg_Q()
    B = _mg_B()
    A = _mg_A()
    CB = "/" + "*"
    CE = "*" + "/"
    n = strlen(s)
    M = ""
    if (!mm && bc == 0) {
        if (substr(strltrim(s), 1, 1) == "*") return(n * "x")
    }
    i = 1
    while (i <= n) {
        ch = substr(s, i, 1)
        c2 = substr(s, i, 2)
        if (bc > 0) {
            if (c2 == CE) {
                bc--
                M = M + "xx"
                i = i + 2
                continue
            }
            if (c2 == CB) {
                bc++
                M = M + "xx"
                i = i + 2
                continue
            }
            M = M + "x"
            i++
            continue
        }
        if (c2 == B + Q) {
            // compound string, may nest
            d = 0
            j = i
            while (j <= n) {
                if (substr(s, j, 2) == B + Q) {
                    d++
                    j = j + 2
                    continue
                }
                if (substr(s, j, 2) == Q + A) {
                    d--
                    j = j + 2
                    if (d == 0) break
                    continue
                }
                j++
            }
            if (j > n + 1) j = n + 1
            M = M + (j - i) * "s"
            i = j
            continue
        }
        if (ch == Q) {
            j = strpos(substr(s, i + 1, .), Q)
            if (j == 0) {
                M = M + (n - i + 1) * "s"
                break
            }
            M = M + (j + 1) * "s"
            i = i + j + 1
            continue
        }
        if (ch == B) {
            // macro reference, may nest
            d = 1
            j = i + 1
            while (j <= n && d > 0) {
                if (substr(s, j, 1) == B) d++
                else if (substr(s, j, 1) == A) d--
                j++
            }
            M = M + (j - i) * "m"
            i = j
            continue
        }
        if (c2 == CB) {
            bc = 1
            M = M + "xx"
            i = i + 2
            continue
        }
        if (c2 == "//") {
            if (i == 1 || mm || substr(s, i - 1, 1) == " ") {
                M = M + (n - i + 1) * "x"
                break
            }
        }
        M = M + "c"
        i++
    }
    return(M)
}

// s with every non-code byte replaced by a space
string scalar _mg_code(string scalar s, string scalar M)
{
    string scalar r
    real scalar i

    r = ""
    for (i=1; i<=strlen(s); i++) {
        if (substr(M, i, 1) == "c") r = r + substr(s, i, 1)
        else r = r + " "
    }
    return(r)
}

real scalar _mg_isword(string scalar ch)
{
    if (ch == "") return(0)
    return(ustrregexm(ch, "^[A-Za-z0-9_]" + char(36)))
}

// last non-space character before position p; a macro reference or a
// string counts as an operand ("a"), comments are skipped
string scalar _mg_prevnb(string scalar s, string scalar M, real scalar p)
{
    real scalar i
    string scalar ch, mk

    for (i=p-1; i>=1; i--) {
        mk = substr(M, i, 1)
        if (mk == "m" || mk == "s") return("a")
        if (mk == "x") continue
        ch = substr(s, i, 1)
        if (ch != " ") return(ch)
    }
    return("")
}

// 0.1.4 (R2): 1 if the + at p joins strings: a string literal (mask "s") is the
// previous or the next non-blank item, or a string function call follows
real scalar _mg_strplus(string scalar s, string scalar M, real scalar p)
{
    real scalar i, n

    n = strlen(s)
    for (i=p-1; i>=1; i--) {
        if (substr(M, i, 1) == "x") continue
        if (substr(s, i, 1) == " " && substr(M, i, 1) == "c") continue
        if (substr(M, i, 1) == "s" && substr(s, i, 1) != " ") return(1)
        break
    }
    for (i=p+1; i<=n; i++) {
        if (substr(M, i, 1) == "x") continue
        if (substr(s, i, 1) == " " && substr(M, i, 1) == "c") continue
        if (substr(M, i, 1) == "s") return(1)
        break
    }
    if (i <= n) {
        if (ustrregexm(substr(s, i, .), "^(strofreal|strtrim|strlower|strupper|strproper|substr|subinstr|sprintf|ustrlower|ustrupper|usubstr|invtokens|st_local|st_global|st_sdata|st_strscalar|char|string)[ ]*[(]")) return(1)
    }
    return(0)
}

// ---- 0.1.5 (R4 stillborn audit) helpers ------------------------------------------
// string-returning functions (a + next to one joins strings)
real scalar _mg_isstrfn(string scalar nm)
{
    return(ustrregexm(nm, "^(strofreal|strtrim|strlower|strupper|strproper|substr|subinstr|sprintf|ustrlower|ustrupper|usubstr|invtokens|st_local|st_global|st_sdata|st_strscalar|char|string|tokens|strreverse|stritrim|strltrim|strrtrim|ustrtrim|regexr|ustrregexra|strtoname|pathjoin|pathbasename|pathsuffix|pathrmsuffix|st_tempname|st_tempfilename|st_dir|st_varname|st_varlabel)" + char(36)))
}

// names declared string (scalar, vector, matrix ...) on a Mata declaration line, appended to sset (" a b ")
string scalar _mg_strdecl(string scalar code, string scalar sset)
{
    string scalar rest, m, nm
    real scalar p

    rest = code
    while (ustrregexm(rest, "\bstring\s+(scalar|vector|rowvector|colvector|matrix)\s+([A-Za-z_][A-Za-z0-9_]*\b(?!\s*\()(\s*,\s*(?!(real|string|numeric|complex|pointer|transmorphic|void|struct)\b)[A-Za-z_][A-Za-z0-9_]*\b(?!\s*\())*)")) {
        m = ustrregexs(0)
        nm = ustrregexs(2)
        nm = subinstr(nm, ",", " ", .)
        while (strpos(nm, "  ")) nm = subinstr(nm, "  ", " ", .)
        sset = sset + strtrim(nm) + " "
        p = strpos(rest, m)
        if (p == 0) break
        rest = substr(rest, p + strlen(m), .)
    }
    return(sset)
}

// 1 if the operand that ends at position e of s is a string (declared name, string function call,
// subscripted string, or a parenthesis that holds a declared string name)
real scalar _mg_strleft(string scalar s, string scalar M, real scalar e, string scalar sset, string scalar fset)
{
    real scalar b, q, d, r, i
    string scalar c, open, nm, ch

    if (e < 1) return(0)
    c = substr(s, e, 1)
    if (_mg_isword(c)) {
        b = e
        while (b > 1 && _mg_isword(substr(s, b - 1, 1)) && substr(M, b - 1, 1) == "c") b--
        nm = substr(s, b, e - b + 1)
        return(strpos(sset, " " + nm + " ") > 0)
    }
    if (c != ")" && c != "]") return(0)
    open = (c == ")" ? "(" : "[")
    d = 0
    for (q=e; q>=1; q--) {
        if (substr(M, q, 1) != "c") continue
        ch = substr(s, q, 1)
        if (ch == c) d++
        else if (ch == open) {
            d--
            if (d == 0) break
        }
    }
    if (q < 1) return(0)
    r = q - 1
    while (r >= 1 && substr(s, r, 1) == " ") r--
    if (r >= 1 && _mg_isword(substr(s, r, 1))) {
        b = r
        while (b > 1 && _mg_isword(substr(s, b - 1, 1))) b--
        nm = substr(s, b, r - b + 1)
        if (c == "]") return(strpos(sset, " " + nm + " ") > 0)
        return(_mg_isstrfn(nm) | strpos(fset, " " + nm + " ") > 0)
    }
    if (c == "]" && r >= 1 && (substr(s, r, 1) == ")" || substr(s, r, 1) == "]")) return(_mg_strleft(s, M, r, sset, fset))
    if (c == ")") {
        // a grouping parenthesis: a declared string name inside
        for (i=q+1; i<e; i++) {
            if (substr(M, i, 1) == "c" && _mg_isword(substr(s, i, 1)) && !_mg_isword(substr(s, i - 1, 1))) {
                b = i
                while (b < e && _mg_isword(substr(s, b + 1, 1))) b++
                if (strpos(sset, " " + substr(s, i, b - i + 1) + " ")) return(1)
                i = b
            }
        }
    }
    return(0)
}

// 1 if the + at p of a Mata line joins strings by declared types: left or right operand
real scalar _mg_strtyped(string scalar s, string scalar M, real scalar p, string scalar sset, string scalar fset)
{
    real scalar i, n, e, b, d
    string scalar nm, ch

    n = strlen(s)
    e = p - 1
    while (e >= 1 && (substr(s, e, 1) == " " || substr(M, e, 1) == "x")) e--
    if (_mg_strleft(s, M, e, sset, fset)) return(1)
    i = p + 1
    while (i <= n && substr(s, i, 1) == " ") i++
    if (i > n) return(0)
    ch = substr(s, i, 1)
    if (_mg_isword(ch) && substr(M, i, 1) == "c") {
        b = i
        while (b < n && _mg_isword(substr(s, b + 1, 1))) b++
        nm = substr(s, i, b - i + 1)
        e = b + 1
        while (e <= n && substr(s, e, 1) == " ") e++
        if (e <= n && substr(s, e, 1) == "(") return(_mg_isstrfn(nm) | strpos(fset, " " + nm + " ") > 0)
        return(strpos(sset, " " + nm + " ") > 0)
    }
    if (ch == "(") {
        d = 0
        for (e=i; e<=n; e++) {
            if (substr(M, e, 1) != "c") continue
            if (substr(s, e, 1) == "(") d++
            if (substr(s, e, 1) == ")") {
                d--
                if (d == 0) break
            }
        }
        for (b=i+1; b<e; b++) {
            if (substr(M, b, 1) == "c" && _mg_isword(substr(s, b, 1)) && !_mg_isword(substr(s, b - 1, 1))) {
                d = b
                while (d < e && _mg_isword(substr(s, d + 1, 1))) d++
                if (strpos(sset, " " + substr(s, b, d - b + 1) + " ")) return(1)
                b = d
            }
        }
    }
    return(0)
}

// 1 if an arithmetic character of a Stata line is no operator: a wildcard (x*), a varlist range or
// wildcard inside egen row...(), a numlist/in range (in 2/5, forv i = 1/3)
real scalar _mg_statanoari(string scalar code, string scalar cw, real scalar p)
{
    string scalar ch, nx, pv

    ch = substr(code, p, 1)
    if (cw == "egen" && ustrregexm(code, "=\s*(row[a-z]+|anycount|anymatch|anyvalue)\s*\(")) return(1)
    if (ch == "/") {
        if (ustrregexm(cw, "^forv")) return(1)
        if (ustrregexm(substr(code, 1, p - 1), "(^|\s)in\s+[^ ]+\s*" + char(36))) return(1)
    }
    if (ch == "*") {
        pv = substr(code, p - 1, 1)
        nx = substr(code, p + 1, 1)
        if ((_mg_isword(pv) || pv == "?") && (nx == " " || nx == ")" || nx == "," || nx == "")) return(1)
    }
    return(0)
}

// 1 if a Mata code line is a bare control header (if (..), else, else if (..), for (..), while (..)),
// i.e. its body is the next line
real scalar _mg_ctlhdr(string scalar tc)
{
    real scalar p, d, i, n

    n = strlen(tc)
    if (ustrregexm(tc, "^(\}\s*)?else" + char(36))) return(1)
    if (!ustrregexm(tc, "^(\}\s*)?(else\s+)?(if|for|while)\s*\(")) return(0)
    p = strpos(tc, "(")
    d = 0
    for (i=p; i<=n; i++) {
        if (substr(tc, i, 1) == "(") d++
        if (substr(tc, i, 1) == ")") {
            d--
            if (d == 0) break
        }
    }
    return(i >= n)
}

string scalar _mg_nextnb(string scalar s, real scalar p)
{
    real scalar i
    string scalar ch

    for (i=p; i<=strlen(s); i++) {
        ch = substr(s, i, 1)
        if (ch != " ") return(ch)
    }
    return("")
}

real scalar _mg_operand(string scalar ch)
{
    if (ch == "") return(0)
    if (_mg_isword(ch)) return(1)
    return(ch == ")" || ch == "]" || ch == "." || ch == _mg_A())
}

// candidate rows: file, line, col, len, op, orig, repl
void _mg_add(string matrix C, string scalar f, real scalar ln, real scalar col,
    real scalar len, string scalar op, string scalar orig, string scalar repl)
{
    C = C \ (f, strofreal(ln), strofreal(col), strofreal(len), op, orig, repl)
}

void _mg_lint(string matrix W, string scalar f, real scalar ln, string scalar msg)
{
    W = W \ (f, strofreal(ln), msg)
}

// mutated number literal(s)
string rowvector _mg_numvar(string scalar t)
{
    real scalar v, k
    string scalar e

    v = strtoreal(t)
    if (v >= .) return(J(1, 0, ""))
    if (ustrregexm(t, "^[0-9]+" + char(36))) {
        if (v > 0) return((strofreal(v + 1), strofreal(v - 1)))
        return(strofreal(v + 1))
    }
    if (ustrregexm(t, "[eE]-([0-9]+)" + char(36))) {
        e = ustrregexs(1)
        k = strtoreal(e)
        if (k > 2) return(subinstr(t, "-" + e, "-" + strofreal(k - 2)))
    }
    if (t == "0.975" || t == ".975") return("0.95")
    if (t == "0.025" || t == ".025") return("0.05")
    if (t == "1.96") return("1.645")
    if (t == "0.05" || t == ".05") return("0.10")
    if (t == "0.5" || t == ".5") return("0.6")
    return(strtrim(strofreal(v * 1.1, "%18.0g")))
}

real scalar _mg_isdecl(string scalar code)
{
    return(ustrregexm(code, "^\s*(real|string|numeric|complex|transmorphic|pointer|struct|class|scalar|matrix|vector|rowvector|colvector|external|static|final|void)\b"))
}

// scan one source file: candidates into C, lint into W
void _mg_scanfile(string scalar f, string scalar path, string matrix C,
    string matrix W, string matrix X)
{
    string colvector L
    string scalar s, t, M, code, cw, ch, c2, nx, pv, tou, B, A, Q, num, pat, ind, probe, mt, tc, rest
    string rowvector nv
    real scalar isMata, mm, inprog, skipblk, bc, fdepth, covnext, prevcont, skipnext
    real scalar ln, n, p, zs, w, k, active, infunc, j, capp, opens, closes, v, len
    real scalar delim, pdepth, pstart, pend, po, pc, prevop, prevhdr, mskip
    string scalar sset, fset

    B = _mg_B()
    A = _mg_A()
    Q = _mg_Q()
    L = _mg_lines(path)
    isMata = (strlower(pathsuffix(path)) == ".mata")
    mm = isMata
    inprog = 0
    skipblk = 0
    bc = 0
    fdepth = 0
    covnext = 0
    prevcont = 0
    skipnext = 0
    delim = 0
    pdepth = 0
    prevop = 0
    prevhdr = 0
    sset = " "
    fset = " "
    tou = "touse"
    for (ln=1; ln<=rows(L); ln++) {
        s = L[ln]
        t = strtrim(s)
        n = strlen(s)
        if (skipblk) {
            if (t == "end") skipblk = 0
            continue
        }
        if (skipnext) {
            skipnext = _mg_endscont(s)
            continue
        }
        if (bc == 0) {
            if (!mm && ustrregexm(t, "^#delimit\s+;")) {
                delim = 1
                continue
            }
            if (!mm && ustrregexm(t, "^#delimit\s+cr")) {
                delim = 0
                continue
            }
            if (ustrregexm(t, "^java\s*:?\s*" + char(36))) {
                if (st_local("mg_l16") == "1") _mg_lint(W, f, ln, "embedded java: block needs Stata 17; for Stata 16 call a jar through javacall")
                skipblk = 1
                continue
            }
            if (ustrregexm(t, "^python\s*:?\s*" + char(36))) {
                skipblk = 1
                continue
            }
            if (!isMata && !mm && ustrregexm(t, "^mata\s*:?\s*" + char(36))) {
                mm = 1
                fdepth = 0
                continue
            }
            if (!isMata && mm && t == "end") {
                mm = 0
                continue
            }
            if (isMata && (t == "mata:" || t == "mata" || t == "end")) continue
            if (!mm && ustrregexm(t, "^program\s+(define\s+)?[A-Za-z_]") && !ustrregexm(t, "^program\s+(drop|dir|list)\b")) {
                inprog = 1
                covnext = 1
                prevcont = 0
                continue
            }
            if (!mm && inprog && t == "end") {
                inprog = 0
                covnext = 0
                continue
            }
        }
        if (!mm && bc == 0 && substr(t, 1, 1) == "*") {
            skipnext = _mg_endscont(s)
            continue
        }
        M = _mg_mask(s, bc, mm)
        code = _mg_code(s, M)
        tc = strtrim(code)
        cw = ""
        if (ustrregexm(code, "^\s*((qui|quietly|noi|noisily|cap|capture)\s+)*([A-Za-z_][A-Za-z0-9_]*)")) cw = ustrregexs(3)
        capp = ustrregexm(code, "^\s*(cap|capture)\s")

        // ---- lint (every code line); Stata 16 rules only with lint16/lintonly
        if (!mm & st_local("mg_l16") == "1") {
            if (cw == "collect") _mg_lint(W, f, ln, "collect needs Stata 17")
            if (cw == "etable") _mg_lint(W, f, ln, "etable needs Stata 17")
            if (cw == "dtable") _mg_lint(W, f, ln, "dtable needs Stata 18")
            if (cw == "fralias") _mg_lint(W, f, ln, "alias variables (fralias) need Stata 18")
            if (cw == "table" && (strpos(code, "statistic(") || strpos(code, "command(") || strpos(code, "nototals"))) {
                _mg_lint(W, f, ln, "table with statistic()/command() is the Stata 17 syntax")
            }
            if (cw == "version" && ustrregexm(code, "version\s+([0-9]+(\.[0-9]+)?)")) {
                if (strtoreal(ustrregexs(1)) > 16.1) _mg_lint(W, f, ln, "version statement above 16")
            }
        }
        if (ustrregexm(s, "_error\(\s*[0-9]*\s*,?\s*" + Q + "([^" + Q + "]*)" + Q)) {
            if (ustrlen(ustrregexs(1)) > 100) _mg_lint(W, f, ln, "Mata _error() message over 100 characters (believed to fail destructively)")
        }
        for (k=1; k<=rows(X); k++) {
            if (ustrregexm(code, X[k, 1])) _mg_lint(W, f, ln, X[k, 2])
        }

        // ---- which lines are mutated -------------------------------------
        infunc = (fdepth > 0)
        active = (mm ? infunc : inprog)
        opens = 0
        closes = 0
        po = 0
        pc = 0
        for (p=1; p<=n; p++) {
            if (substr(M, p, 1) != "c") continue
            if (substr(s, p, 1) == "{") opens++
            if (substr(s, p, 1) == "}") closes++
            if (substr(s, p, 1) == "(" || substr(s, p, 1) == "[") po++
            if (substr(s, p, 1) == ")" || substr(s, p, 1) == "]") pc++
        }
        // 0.1.5: a Mata statement that spans lines (open parenthesis, trailing operator) or the body of a
        // bare if/else/for/while line must not be deleted alone
        pstart = pdepth
        pend = max((0, pdepth + po - pc))
        pdepth = (mm ? pend : 0)
        mskip = (mm & (pstart > 0 | pend > 0 | prevop | prevhdr | (tc != "" & ustrregexm(tc, "[-+*/,&|=<>:^" + char(92) + char(92) + "]" + char(36)))))
        // string names by declaration (Mata): a function header resets the variables
        if (mm && tc != "" && _mg_isdecl(code)) {
            if (fdepth == 0 && ustrregexm(code, "^\s*string\s+(scalar|vector|rowvector|colvector|matrix)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(")) fset = fset + ustrregexs(2) + " "
            if (fdepth == 0 && ustrregexm(code, "[A-Za-z_][A-Za-z0-9_]*\s*\(")) sset = " "
            sset = _mg_strdecl(code, sset)
        }

        if (active && tc != "") {
            // ---- COV probe before the first statement of a block ------------
            if (covnext) {
                if (substr(tc, 1, 1) == "}" || substr(tc, 1, 4) == "else") covnext = 0
                else if (!(mm && _mg_isdecl(code)) && !prevcont && !delim) {
                    ind = substr(s, 1, strlen(s) - strlen(strltrim(s)))
                    probe = (mm ? "_error(9999)" : "exit 9999")
                    _mg_add(C, f, ln, 0, 0, "COV", "", ind + probe)
                    covnext = 0
                }
            }

            // ---- line operators ---------------------------------------------
            if (!mm) {
                if (cw == "marksample" && ustrregexm(code, "marksample\s+([A-Za-z_][A-Za-z0-9_]*)")) tou = ustrregexs(1)
                // DEL
                if (!capp && opens == 0 && closes == 0 && !prevcont && !_mg_endscont(s) && !delim) {
                    if (anyof(("generate", "gen", "g", "replace", "egen", "drop", "keep", "scalar", "matrix", "mat"), cw) ||
                        (anyof(("local", "loc", "global", "gl"), cw) && ustrregexm(code, "^\s*(local|loc|global|gl)\s+[A-Za-z_][A-Za-z0-9_]*\s*=[^=]"))) {
                        _mg_add(C, f, ln, 1, n, "DEL", s, "")
                    }
                    if (anyof(("return", "ereturn", "sreturn"), cw) && ustrregexm(code, "return\s+(scalar|local|matrix)\b")) {
                        _mg_add(C, f, ln, 1, n, "RET", s, "")
                    }
                    if (anyof(("confirm", "error"), cw) || (cw == "exit" && ustrregexm(code, "exit\s+[1-9]"))) {
                        _mg_add(C, f, ln, 1, n, "ERR", s, "")
                    }
                    if (cw == "markout") _mg_add(C, f, ln, 1, n, "SMP", s, "")
                }
                // ERR: drop a capture prefix
                if (capp && !delim && substr(strrtrim(tc), -1, 1) != "{" && !ustrregexm(code, "^\s*(cap|capture)\s+(noisily\s+|noi\s+)?(program|log|file|mata|window|erase|rm|which|findfile|confirm)\b")) {
                    if (ustrregexm(s, "^\s*(capture|cap)\s+")) {
                        mt = ustrregexs(0)
                        w = strlen(mt) - strlen(strltrim(mt)) + 1
                        _mg_add(C, f, ln, w, strlen(strtrim(mt)) + 1, "ERR", substr(s, w, strlen(strtrim(mt)) + 1), "")
                    }
                }
                // SMP: if touse / esample(touse)
                if (cw != "marksample" && cw != "markout") {
                    pat = " if " + B + tou + A
                    p = strpos(s, pat)
                    if (p > 0 && substr(M, p + 1, 1) == "c") {
                        nx = _mg_nextnb(s, p + strlen(pat))
                        if (nx != "&" && nx != "|") _mg_add(C, f, ln, p, strlen(pat), "SMP", pat, "")
                    }
                    pat = "esample(" + B + tou + A + ")"
                    p = strpos(s, pat)
                    if (p > 0 && substr(M, p, 1) == "c") _mg_add(C, f, ln, p, strlen(pat), "SMP", pat, "")
                }
                // WGT
                if (cw != "syntax") {
                    pat = "[" + B + "weight" + A + B + "exp" + A + "]"
                    p = strpos(s, pat)
                    if (p > 0 && substr(M, p, 1) == "c") _mg_add(C, f, ln, p, strlen(pat), "WGT", pat, "")
                    if (ustrregexm(code, "\[\s*(fweight|fw)\s*=")) {
                        mt = ustrregexs(1)
                        p = strpos(code, mt + "=")
                        if (p == 0) p = strpos(code, mt + " ")
                        if (p > 0) _mg_add(C, f, ln, p, strlen(mt), "WGT", mt, (mt == "fw" ? "aw" : "aweight"))
                    }
                }
                // SRT: by g (t):  ->  by g:
                if (ustrregexm(code, "^\s*(bysort|bys|by)\s+[^:(]*(\([^)]*\))\s*:")) {
                    mt = ustrregexs(2)
                    p = strpos(code, mt)
                    if (p > 0) _mg_add(C, f, ln, p, strlen(mt), "SRT", mt, "")
                }
                // MAC: local x = expr  ->  local x expr
                if (anyof(("local", "loc", "global", "gl"), cw) && ustrregexm(code, "^(\s*(local|loc|global|gl)\s+[A-Za-z_][A-Za-z0-9_]*\s*)=[^=]")) {
                    p = strlen(ustrregexs(1)) + 1
                    _mg_add(C, f, ln, p, 1, "MAC", "=", "")
                }
                // OPT: numeric defaults in syntax; level macro
                if (cw == "syntax") {
                    rest = code
                    w = 0
                    while (ustrregexm(rest, "\((integer|real)\s+(-?[0-9.]+)\s*\)")) {
                        mt = ustrregexs(0)
                        num = ustrregexs(2)
                        p = strpos(rest, mt)
                        j = strpos(mt, num)
                        v = strtoreal(num)
                        if (v < .) _mg_add(C, f, ln, w + p + j - 1, strlen(num), "OPT", num, strofreal(v + 1))
                        w = w + p + strlen(mt) - 1
                        rest = substr(rest, p + strlen(mt), .)
                    }
                }
                else {
                    pat = B + "level" + A
                    p = strpos(s, pat)
                    if (p > 0 && substr(M, p, 1) == "m") _mg_add(C, f, ln, p, strlen(pat), "OPT", pat, "95")
                }
            }
            else {
                // Mata line operators
                if (!_mg_isdecl(code) && opens == 0 && closes == 0 && !prevcont && !mskip) {
                    if (ustrregexm(code, "^\s*[A-Za-z_][A-Za-z0-9_]*(\[[^\]]*\])?\s*(=|\+=|-=|\*=)[^=]") &&
                        !ustrregexm(code, "^\s*(for|if|while|return|else)\b")) {
                        _mg_add(C, f, ln, 1, n, "DEL", s, "")
                    }
                    if (ustrregexm(code, "st_(numscalar|global|matrix|local)\(") && (strpos(s, Q + "r(") || strpos(s, Q + "e(") || strpos(s, "st_local("))) {
                        _mg_add(C, f, ln, 1, n, "RET", s, "")
                    }
                    if (strpos(code, "_error(") || strpos(code, "exit(error(")) {
                        _mg_add(C, f, ln, 1, n, "ERR", s, "")
                    }
                }
            }
            // MIS (both modes)
            pat = "(?<!&)&&?\s*!\s*(missing|mi)\([^()]*\)"
            if (ustrregexm(s, pat)) {
                mt = ustrregexs(0)
                p = strpos(s, mt)
                if (p > 0 && substr(M, p, 1) == "c") _mg_add(C, f, ln, p, strlen(mt), "MIS", mt, "")
            }
            pat = "!\s*(missing|mi)\([^()]*\)\s*&&?"
            if (ustrregexm(s, pat)) {
                mt = ustrregexs(0)
                p = strpos(s, mt)
                if (p > 0 && substr(M, p, 1) == "c") _mg_add(C, f, ln, p, strlen(mt), "MIS", mt, "")
            }
            pat = "(?<!&)&&?\s*(" + B + ")?[A-Za-z_][A-Za-z0-9_]*(" + A + ")?\s*<\s*\.(?![0-9a-z])"
            if (ustrregexm(s, pat)) {
                mt = ustrregexs(0)
                p = strpos(s, mt)
                if (p > 0 && substr(M, p, 1) == "c") _mg_add(C, f, ln, p, strlen(mt), "MIS", mt, "")
            }

            // XMS (both modes): extended missing values .a-.z
            //   x < .  ->  x != .     (lets .a-.z through as if they were data)
            //   x >= . ->  x == .     (misses .a-.z)
            //   missing(x) -> (x == .)
            pat = "<\s*\.(?![0-9A-Za-z_])"
            if (ustrregexm(s, pat)) {
                mt = ustrregexs(0)
                p = strpos(s, mt)
                if (p > 0 && substr(M, p, 1) == "c") _mg_add(C, f, ln, p, strlen(mt), "XMS", mt, "!= .")
            }
            pat = ">=\s*\.(?![0-9A-Za-z_])"
            if (ustrregexm(s, pat)) {
                mt = ustrregexs(0)
                p = strpos(s, mt)
                if (p > 0 && substr(M, p, 1) == "c") _mg_add(C, f, ln, p, strlen(mt), "XMS", mt, "== .")
            }
            pat = "(?<![A-Za-z0-9_])(missing|mi)\(\s*([^(),]+?)\s*\)"
            if (ustrregexm(s, pat)) {
                mt = ustrregexs(0)
                nx = ustrregexs(2)
                p = strpos(s, mt)
                if (ustrregexm(nx, "^[A-Za-z_][A-Za-z0-9_]*")) pv = ustrregexs(0)
                else pv = ""
                // 0.1.5: missing(u) of a declared string u would become u == . (type mismatch)
                if (p > 0 && substr(M, p, 1) == "c" && !(mm && pv != "" && strpos(sset, " " + pv + " "))) _mg_add(C, f, ln, p, strlen(mt), "XMS", mt, "(" + nx + " == .)")
            }

            // ---- token operators in the expression zone ---------------------
            if (mm) {
                zs = (_mg_isdecl(code) ? n + 1 : 1)
            }
            else {
                zs = n + 1
                for (p=1; p<=n; p++) {
                    if (substr(code, p, 1) != "=") continue
                    if (anyof(("=", "!", "<", ">", "~"), substr(code, p - 1, 1))) continue
                    if (substr(code, p + 1, 1) == "=") continue
                    zs = p + 1
                    break
                }
                w = strpos(" " + code + " ", " if ")
                if (w > 0 && w + 2 < zs) zs = w + 2
                if (anyof(("assert", "while", "if"), cw)) {
                    w = strpos(code, cw)
                    if (w > 0 && w + strlen(cw) < zs) zs = w + strlen(cw)
                }
                w = strpos(code, "cond(")
                if (w > 0 && w < zs) zs = w
                if (anyof(("version", "syntax", "args", "tempvar", "tempname", "tempfile", "foreach", "forvalues"), cw)) zs = n + 1
            }
            p = zs
            while (p <= n) {
                if (substr(M, p, 1) != "c") {
                    p++
                    continue
                }
                ch = substr(s, p, 1)
                c2 = substr(s, p, 2)
                pv = substr(s, p - 1, 1)
                // two-character comparisons
                if (c2 == "==" || c2 == "!=" || c2 == "~=" || c2 == "<=" || c2 == ">=") {
                    if (substr(M, p + 1, 1) == "c") {
                        _mg_add(C, f, ln, p, 2, "REL", c2, (c2 == "==" ? "!=" : (c2 == "<=" ? "<" : (c2 == ">=" ? ">" : "=="))))
                    }
                    p = p + 2
                    continue
                }
                if (ch == "<" && substr(s, p + 1, 1) != "<" && pv != "<" && pv != "-") {
                    _mg_add(C, f, ln, p, 1, "REL", "<", "<=")
                    p++
                    continue
                }
                if (ch == ">" && pv != "-" && pv != ">" && substr(s, p + 1, 1) != ">") {
                    _mg_add(C, f, ln, p, 1, "REL", ">", ">=")
                    p++
                    continue
                }
                // logical
                if (c2 == "&&" || c2 == "||") {
                    if (mm && _mg_operand(_mg_prevnb(s, M, p))) _mg_add(C, f, ln, p, 2, "LOG", c2, (c2 == "&&" ? "||" : "&&"))
                    p = p + 2
                    continue
                }
                if (ch == "&" || ch == "|") {
                    // 0.1.4 (R1): the | of a Mata range subscript [| a \ b |] is no operator
                    if (mm && ch == "|" && (_mg_prevnb(s, M, p) == "[" || _mg_nextnb(s, p + 1) == "]")) {
                        p++
                        continue
                    }
                    // 0.1.5: a unary & (Mata address-of) has no operand before it
                    if (_mg_operand(_mg_prevnb(s, M, p))) _mg_add(C, f, ln, p, 1, "LOG", ch, (ch == "&" ? "|" : "&"))
                    p++
                    continue
                }
                if (ch == "!" && substr(s, p + 1, 1) != "=") {
                    nx = _mg_nextnb(s, p + 1)
                    if (nx == "(" || _mg_isword(nx) || nx == B) _mg_add(C, f, ln, p, 1, "NEG", "!", "")
                    p++
                    continue
                }
                // Mata element-wise operators and transpose
                if (mm && (c2 == ":*" || c2 == ":/")) {
                    _mg_add(C, f, ln, p, 2, "MAT", c2, substr(c2, 2, 1))
                    p = p + 2
                    continue
                }
                if (mm && ch == A && (_mg_isword(pv) || pv == ")" || pv == "]")) {
                    // 0.1.5: dropping the transpose sign of X-prime-X would glue two names
                    nx = substr(s, p + 1, 1)
                    if (!_mg_isword(nx) && nx != "(" && nx != B) _mg_add(C, f, ln, p, 1, "MAT", A, "")
                    p++
                    continue
                }
                // _n / _N and [_n-1] / [_n+1]
                if ((c2 == "_n" || c2 == "_N") && !_mg_isword(pv) && !_mg_isword(substr(s, p + 2, 1))) {
                    mt = substr(s, p, 4)
                    if (mt == "_n-1" || mt == "_n+1") {
                        _mg_add(C, f, ln, p, 4, "SRT", mt, (mt == "_n-1" ? "_n+1" : "_n-1"))
                        p = p + 4
                        continue
                    }
                    _mg_add(C, f, ln, p, 2, "SRT", c2, (c2 == "_n" ? "_N" : "_n"))
                    p = p + 2
                    continue
                }
                // arithmetic
                if (!mm && (ch == "+" || ch == "-" || ch == "*" || ch == "/") && _mg_statanoari(code, cw, p)) {
                    p++
                    continue
                }
                if (ch == "+" || ch == "-") {
                    nx = substr(s, p + 1, 1)
                    pv = _mg_prevnb(s, M, p)
                    if (nx != "+" && nx != "-" && nx != "=" && nx != ">" && substr(s, p - 1, 1) != ch && _mg_operand(pv)) {
                        if (!(ustrregexm(substr(s, 1, p - 1), "[0-9.][eE]" + char(36))) && !(ch == "+" && (_mg_strplus(s, M, p) || (mm && _mg_strtyped(s, M, p, sset, fset))))) {
                            _mg_add(C, f, ln, p, 1, "ARI", ch, (ch == "+" ? "-" : "+"))
                        }
                    }
                    p++
                    continue
                }
                if ((ch == "*" || ch == "/") && substr(s, p - 1, 1) != ":") {
                    nx = substr(s, p + 1, 1)
                    pv = _mg_prevnb(s, M, p)
                    if (nx != "*" && nx != "/" && nx != "=" && substr(s, p - 1, 1) != "/" && _mg_operand(pv)) {
                        _mg_add(C, f, ln, p, 1, "ARI", ch, (ch == "*" ? "/" : "*"))
                    }
                    p++
                    continue
                }
                // functions: sqrt( rows( cols( invsym( cholinv(
                if (!_mg_isword(pv)) {
                    if (substr(s, p, 5) == "sqrt(") {
                        _mg_add(C, f, ln, p, 4, "VAR", "sqrt", "")
                        p = p + 4
                        continue
                    }
                    if (mm && (substr(s, p, 5) == "rows(" || substr(s, p, 5) == "cols(")) {
                        mt = substr(s, p, 4)
                        _mg_add(C, f, ln, p, 4, "MAT", mt, (mt == "rows" ? "cols" : "rows"))
                        p = p + 4
                        continue
                    }
                    if (mm && substr(s, p, 7) == "invsym(") {
                        _mg_add(C, f, ln, p, 6, "MAT", "invsym", "cholinv")
                        p = p + 6
                        continue
                    }
                    if (mm && substr(s, p, 8) == "cholinv(") {
                        _mg_add(C, f, ln, p, 7, "MAT", "cholinv", "invsym")
                        p = p + 7
                        continue
                    }
                }
                // number literals
                if ((ustrregexm(ch, "[0-9]") || (ch == "." && ustrregexm(substr(s, p + 1, 1), "[0-9]"))) && !_mg_isword(pv) && pv != ".") {
                    if (ustrregexm(substr(s, p, .), "^[0-9]*\.?[0-9]+([eE][-+]?[0-9]+)?")) {
                        num = ustrregexs(0)
                        len = strlen(num)
                        nx = substr(s, p + len, 1)
                        if (!_mg_isword(nx) && nx != "(" && substr(M, p, len) == len * "c" && cw != "version") {
                            nv = _mg_numvar(num)
                            for (k=1; k<=cols(nv); k++) {
                                if (nv[k] != num) _mg_add(C, f, ln, p, len, "CON", num, nv[k])
                            }
                        }
                        p = p + len
                        continue
                    }
                }
                // identifiers: skip the whole word
                if (_mg_isword(ch)) {
                    while (p <= n && _mg_isword(substr(s, p, 1))) p++
                    continue
                }
                p++
            }
        }

        // ---- state after the line --------------------------------------------
        if (mm) {
            if (!infunc && opens > 0 && ustrregexm(code, "^\s*(struct|class)\s")) {
                // a struct or class definition: no probes inside
            }
            else if (opens > closes && substr(strrtrim(tc), -1, 1) == "{") covnext = 1
            fdepth = fdepth + opens - closes
            if (fdepth < 0) fdepth = 0
            if (!infunc && fdepth > 0 && ustrregexm(code, "^\s*(struct|class)\s")) {
                // skip struct bodies: treat as outside a function
                fdepth = 0
                k = ln
                while (k < rows(L) && !ustrregexm(L[k], "^\s*\}")) k++
                ln = k
            }
        }
        else if (inprog && tc != "") {
            if (substr(strrtrim(tc), -1, 1) == "{" && !capp) covnext = 1
        }
        if (tc != "") {
            prevcont = _mg_endscont(s)
            prevop = (mm & ustrregexm(tc, "[-+*/,&|=<>:^" + char(92) + char(92) + "]" + char(36)))
            prevhdr = (mm ? _mg_ctlhdr(tc) : 0)
        }
    }
}

// lint of a test file: error tests that check only for a nonzero return code
void _mg_testlint(string scalar path, string matrix W)
{
    string colvector L
    real scalar ln, bc
    string scalar M, code

    L = _mg_lines(path)
    bc = 0
    for (ln=1; ln<=rows(L); ln++) {
        M = _mg_mask(L[ln], bc, 0)
        code = _mg_code(L[ln], M)
        if (ustrregexm(code, "^\s*assert\s+_rc\s*(!=\s*0|>\s*0)?\s*" + char(36)) ||
            ustrregexm(L[ln], "^\s*rcof\s.*(!=|>)\s*0\s*" + char(36))) {
            _mg_lint(W, path, ln, "error test checks only for a nonzero return code: assert the specific code, e.g. rcof " + _mg_Q() + "..." + _mg_Q() + " == 198")
        }
    }
}

// operator weights from knowledge/mutation_stats.csv: (1 + gaps) / (1 + equivalents + stillborn)
real rowvector _mg_weights(string rowvector ops, string scalar path)
{
    real rowvector w, gap, eq
    string colvector L
    string rowvector f, H
    real scalar i, k, co, cg, ce, cs

    w = J(1, cols(ops), 1)
    if (path == "") return(w)
    L = _mg_lines(path)
    if (rows(L) < 2) return(w)
    H = strlower(strtrim(_mg_split(L[1], ",")))
    co = 0
    cg = 0
    ce = 0
    cs = 0
    for (k=1; k<=cols(H); k++) {
        if (H[k] == "op") co = k
        if (H[k] == "survived_gap") cg = k
        if (H[k] == "survived_equivalent") ce = k
        if (H[k] == "stillborn") cs = k
    }
    if (co == 0) return(w)
    gap = J(1, cols(ops), 0)
    eq = J(1, cols(ops), 0)
    for (i=2; i<=rows(L); i++) {
        f = strtrim(_mg_split(L[i], ","))
        if (cols(f) < cols(H)) continue
        for (k=1; k<=cols(ops); k++) {
            if (strupper(f[co]) != ops[k]) continue
            if (cg) gap[k] = gap[k] + (strtoreal(f[cg]) < . ? strtoreal(f[cg]) : 0)
            if (ce) eq[k] = eq[k] + (strtoreal(f[ce]) < . ? strtoreal(f[ce]) : 0)
            if (cs) eq[k] = eq[k] + (strtoreal(f[cs]) < . ? strtoreal(f[cs]) : 0)
        }
    }
    for (k=1; k<=cols(ops); k++) {
        w[k] = (1 + gap[k]) / (1 + eq[k])
        if (w[k] < 0.25) w[k] = 0.25
        if (w[k] > 4) w[k] = 4
    }
    return(w)
}

// stratified random sample of the candidate rows (COV probes are all kept)
real colvector _mg_sample(string matrix C, real scalar mx, real scalar seed,
    string scalar statspath)
{
    string rowvector ops
    real rowvector w, q, avail
    real colvector keep, g, u, o
    real scalar i, k, left, tot, changed

    keep = J(rows(C), 1, 0)
    ops = J(1, 0, "")
    for (i=1; i<=rows(C); i++) {
        if (C[i, 5] == "COV") keep[i] = 1
        else if (!anyof(ops, C[i, 5])) ops = ops, C[i, 5]
    }
    if (cols(ops) == 0) return(selectindex(keep))
    avail = J(1, cols(ops), 0)
    for (k=1; k<=cols(ops); k++) avail[k] = sum(C[., 5] :== ops[k])
    if (sum(avail) <= mx) {
        return(selectindex(J(rows(C), 1, 1)))
    }
    w = _mg_weights(ops, statspath)
    q = J(1, cols(ops), 0)
    tot = sum(w)
    for (k=1; k<=cols(ops); k++) q[k] = min((avail[k], max((1, floor(mx * w[k] / tot)))))
    // more groups than mx: take from the largest quotas until the total fits
    while (sum(q) > mx) {
        k = 1
        for (i=2; i<=cols(q); i++) if (q[i] > q[k]) k = i
        q[k] = q[k] - 1
    }
    // hand out what is left, one at a time, to groups with candidates left
    left = mx - sum(q)
    changed = 1
    while (left > 0 && changed) {
        changed = 0
        for (k=1; k<=cols(ops); k++) {
            if (left > 0 && q[k] < avail[k]) {
                q[k] = q[k] + 1
                left--
                changed = 1
            }
        }
    }
    rseed(seed)
    for (k=1; k<=cols(ops); k++) {
        g = selectindex(C[., 5] :== ops[k])
        u = runiform(rows(g), 1)
        o = order(u, 1)
        for (i=1; i<=q[k]; i++) keep[g[o[i]]] = 1
    }
    return(selectindex(keep))
}

real scalar _mg_hcol(string rowvector H, string scalar name)
{
    real scalar i

    for (i=1; i<=cols(H); i++) if (H[i] == name) return(i)
    return(0)
}

string scalar _mg_join(string rowvector v, string scalar sep)
{
    string scalar r
    real scalar i

    r = ""
    for (i=1; i<=cols(v); i++) {
        if (i > 1) r = r + sep
        r = r + v[i]
    }
    return(r)
}

// ---- known-equivalent rules (0.1.2) ------------------------------------------
// Candidates that match a rule are not sampled; they go to the end of the
// manifest with status equivalent (or tolerated) and note "rule <TAG>: ...",
// so they are visible and can be run by clearing the status. noequiv: off.
//   XMSMATA  XMS on a line inside a Mata function that reads no Stata data,
//            matrix, scalar or macro: Mata's own numbers never hold .a-.z
//   SMPTEMP  SMP drops " if touse" from gen/egen of a tempvar that every other
//            line of the program uses only together with touse (Mata reads the
//            touse rows only), so values outside the sample are never read
//   DISP     CON/ARI inside a display directive (_s() _skip() _col() _column()
//            _dup() _n() _newline()): spacing only (tolerated)

// a Mata function header at column 1 (as mutrun's context rule)
real scalar _mg_fhdr(string scalar s)
{
    return(ustrregexm(s, "^(real|string|void|transmorphic|numeric|pointer|struct|class|function|matrix|scalar)[A-Za-z0-9_ ]*[ ]([A-Za-z_][A-Za-z0-9_]*)[ ]*[(]"))
}

// 1 for lines inside a mata block (a .mata file: every line)
real colvector _mg_mmvec(string colvector L, real scalar isMata)
{
    real colvector v
    real scalar i, mm
    string scalar t

    v = J(rows(L), 1, isMata)
    if (isMata) return(v)
    mm = 0
    for (i=1; i<=rows(L); i++) {
        t = strtrim(L[i])
        if (!mm && ustrregexm(t, "^mata\s*:?\s*" + char(36))) {
            mm = 1
            continue
        }
        if (mm && t == "end") {
            mm = 0
            continue
        }
        v[i] = mm
    }
    return(v)
}

// 1 for lines of a Mata function that reads nothing from Stata
real colvector _mg_xmsok(string colvector L, real colvector mmv)
{
    real colvector ok
    real scalar i, j, s, rd

    ok = J(rows(L), 1, 0)
    i = 1
    while (i <= rows(L)) {
        if (mmv[i] && _mg_fhdr(L[i])) {
            s = i
            rd = 0
            j = i
            while (j <= rows(L)) {
                if (!mmv[j] || (j > s && _mg_fhdr(L[j]))) break
                if (ustrregexm(L[j], "(^|[^A-Za-z0-9_])_?st_(data|sdata|view|sview|matrix|numscalar|strscalar|local|global)[ ]*[(]")) rd = 1
                j++
            }
            if (!rd) ok[|s \ j - 1|] = J(j - s, 1, 1)
            i = j
        }
        else i++
    }
    return(ok)
}

// lines a..b joined (continuation /// removed)
string scalar _mg_logical(string colvector L, real scalar a, real scalar b)
{
    string scalar t, x
    real scalar k

    t = ""
    for (k=a; k<=b; k++) {
        x = L[k]
        if (k < b) x = regexr(strrtrim(x), "///" + char(36), " ")
        t = t + x
    }
    return(t)
}

real scalar _mg_smptemp(string colvector L, real colvector mmv, real scalar ln,
    real scalar col, string scalar orig)
{
    string scalar B, A, tou, nm, txt
    real scalar a, b, s, e, k, kb, decl

    B = _mg_B()
    A = _mg_A()
    if (mmv[ln]) return(0)
    if (!ustrregexm(orig, "^ if " + B + "([A-Za-z_][A-Za-z0-9_]*)" + A + char(36))) return(0)
    tou = ustrregexs(1)
    a = ln
    while (a > 1) {
        if (!_mg_endscont(L[a - 1])) break
        a--
    }
    b = ln
    while (b < rows(L)) {
        if (!_mg_endscont(L[b])) break
        b++
    }
    txt = _mg_logical(L, a, b)
    if (!ustrregexm(txt, "^\s*(else\s+)?(if\s.*?\s)?((qui|quietly|noi|noisily)\s+)*(gen|gene|gener|genera|generat|generate|g|egen)\s+((byte|int|long|float|double|str[0-9]+|strL)\s+)?" + B + "([A-Za-z_][A-Za-z0-9_]*)" + A + "\s*=")) return(0)
    nm = ustrregexs(8)
    // the dropped if must come after the = (not an if prefix)
    if (ln == a && col < strpos(L[ln], "=")) return(0)
    // the program around it (an ado program, outside mata blocks)
    s = a
    while (s >= 1) {
        if (!mmv[s] && ustrregexm(L[s], "^\s*program\s+(define\s+)?[A-Za-z_]")) break
        s--
    }
    if (s < 1) return(0)
    e = b
    while (e <= rows(L)) {
        if (!mmv[e] && strtrim(L[e]) == "end") break
        e++
    }
    // nm must be a tempvar of this program
    decl = 0
    for (k=s; k<=e && k<=rows(L); k++) {
        if (ustrregexm(L[k], "^\s*tempvar\s")) {
            if (anyof(tokens(strtrim(L[k])), nm)) decl = 1
        }
    }
    if (!decl) return(0)
    // every other line of the program that uses nm also uses touse
    k = s + 1
    while (k < e && k <= rows(L)) {
        kb = k
        while (kb < rows(L)) {
            if (!_mg_endscont(L[kb])) break
            kb++
        }
        if (k != a) {
            txt = _mg_logical(L, k, kb)
            if (strpos(txt, B + nm + A) && !strpos(txt, B + tou + A)) return(0)
        }
        k = kb + 1
    }
    return(1)
}

real scalar _mg_disp(string scalar s, real scalar col, real scalar len)
{
    string scalar rest, mt, pat
    real scalar off, p

    if (!ustrregexm(s, "(^|[ ])(di|dis|disp|displ|displa|display)[ ]")) return(0)
    pat = "(?<![A-Za-z0-9_])(_s|_skip|_col|_column|_dup|_n|_newline)[(][^()]*[)]"
    rest = s
    off = 0
    while (ustrregexm(rest, pat)) {
        mt = ustrregexs(0)
        p = strpos(rest, mt)
        if (col >= off + p && col + len <= off + p + strlen(mt)) return(1)
        off = off + p + strlen(mt) - 1
        rest = substr(rest, p + strlen(mt), .)
    }
    return(0)
}

// rule tag of each candidate ("" = none)
string colvector _mg_equiv(string matrix C, string rowvector files, string scalar dir)
{
    string colvector E, L
    real colvector mmv, xok, w
    string scalar f, op, path
    real scalar i, k, r, ln, col, len

    E = J(rows(C), 1, "")
    for (i=1; i<=cols(files); i++) {
        f = files[i]
        w = selectindex(C[., 1] :== f)
        if (length(w) == 0) continue
        path = _mg_abs(f, dir)
        L = _mg_lines(path)
        mmv = _mg_mmvec(L, (strlower(pathsuffix(path)) == ".mata"))
        xok = _mg_xmsok(L, mmv)
        for (k=1; k<=length(w); k++) {
            r = w[k]
            op = C[r, 5]
            ln = strtoreal(C[r, 2])
            col = strtoreal(C[r, 3])
            len = strtoreal(C[r, 4])
            if (ln >= . || ln < 1 || ln > rows(L)) continue
            if (op == "XMS" && mmv[ln] && xok[ln]) E[r] = "XMSMATA"
            else if (op == "SMP" && _mg_smptemp(L, mmv, ln, col, C[r, 6])) E[r] = "SMPTEMP"
            else if ((op == "CON" || op == "ARI") && !mmv[ln] && _mg_disp(L[ln], col, len)) E[r] = "DISP"
        }
    }
    return(E)
}

string scalar _mg_rulenote(string scalar tag)
{
    if (tag == "XMSMATA") return("rule XMSMATA: extended missing values inside a Mata function that reads no Stata data (mutgen; clear the status to run it)")
    if (tag == "SMPTEMP") return("rule SMPTEMP: tempvar made with if touse and read only together with touse (mutgen; clear the status to run it)")
    if (tag == "DISP") return("rule DISP: display spacing only (mutgen; clear the status to run it)")
    return("rule " + tag)
}

void _mg_run()
{
    string matrix C, W, X, O, S, RQ
    string colvector RE
    string rowvector files, H, opsel, ops, tags
    string colvector out, L, oldkey, oldstat, oldnote
    string scalar dir, f, path, saving, key, statspath, st, nt
    real colvector sel, o
    real scalar i, k, nai, ncov, nmax, cid, cfi, cli, cco, cop, cor, cre, cst, cno, ok

    dir = st_local("dir")
    saving = st_local("saving")
    statspath = st_local("stats")
    files = _mg_split(substr(st_local("flist"), 2, .), "|")
    C = J(0, 7, "")
    W = J(0, 3, "")
    X = J(0, 2, "")
    if (st_local("lintfile") != "") {
        // one rule per line: regular expression <tab> message (# = comment)
        L = subinstr(cat(st_local("lintfile")), char(13), "", .)
        for (i=1; i<=rows(L); i++) {
            if (strtrim(L[i]) == "" || substr(strltrim(L[i]), 1, 1) == "#") continue
            H = _mg_split(L[i], char(9))
            if (cols(H) >= 2) X = X \ (H[1], H[2])
        }
    }

    for (i=1; i<=cols(files); i++) {
        f = files[i]
        path = _mg_abs(f, dir)
        _mg_scanfile(f, path, C, W, X)
    }
    if (st_local("testlint") != "") _mg_testlint(st_local("testlint"), W)

    // ---- lint report ----------------------------------------------------
    if (rows(W)) {
        printf("\n{txt}Lint (%g):\n", rows(W))
        for (i=1; i<=rows(W); i++) printf("{err}  %s:%s{txt}  %s\n", W[i, 1], W[i, 2], W[i, 3])
    }
    else printf("{txt}Lint: nothing found (%s%s)\n", (st_local("mg_l16") == "1" ? "Stata 16 features" : "Stata 16 check off: lint16"), (st_local("testlint") != "" ? ", test file" : ""))
    st_local("mgo_nfiles", strofreal(cols(files)))
    st_local("mgo_nlint", strofreal(sum(W[., 1] :!= st_local("testlint"))))
    st_local("mgo_ntlint", strofreal(sum(W[., 1] :== st_local("testlint"))))
    st_local("mgo_ncand", strofreal(rows(C)))
    st_local("mgo_n", "0")
    st_local("mgo_ncov", "0")
    st_local("mgo_maxeff", st_local("max"))
    st_local("mgo_nai", "0")
    st_local("mgo_nequiv", "0")
    if (st_local("lintonly") != "") return

    // ---- operator selection ----------------------------------------------
    opsel = tokens(st_local("operators"))
    if (cols(opsel) | st_local("cov") == "nocov") {
        sel = J(rows(C), 1, 1)
        for (i=1; i<=rows(C); i++) {
            if (cols(opsel) && !anyof(opsel, C[i, 5])) sel[i] = 0
            if (st_local("cov") == "nocov" && C[i, 5] == "COV") sel[i] = 0
        }
        C = select(C, sel)
    }
    // ---- known-equivalent rules: out of the sample, listed at the end ------
    RE = J(rows(C), 1, "")
    if (st_local("equiv") != "noequiv" && rows(C)) RE = _mg_equiv(C, files, dir)
    RQ = J(0, 7, "")
    if (rows(C)) {
        RQ = select(C, RE :!= "")
        C = select(C, RE :== "")
        RE = select(RE, RE :!= "")
    }
    if (rows(RQ)) {
        o = order((RQ[., 1], strofreal(strtoreal(RQ[., 2]), "%12.0f"), strofreal(strtoreal(RQ[., 3]), "%12.0f")), (1, 2, 3))
        RQ = RQ[o, .]
        RE = RE[o]
    }
    nmax = strtoreal(st_local("max"))
    // ids 1-999 hold the COV probes and the sample together (M1, stpaf
    // 2026-12-08: before 0.1.3 the rows were cut at 999 in file order, so the
    // end of the source got no mutants and no message). max() counts the
    // mutants besides the probes, so it is lowered to what is left of 999.
    ncov = (rows(C) ? sum(C[., 5] :== "COV") : 0)
    if (ncov >= 999) {
        S = select(C, C[., 5] :== "COV")
        printf("{err}%g COV probes do not fit in ids 1-999: only the first 999 are kept (up to %s line %s) and no other mutants are generated;{txt}\n", ncov, S[999, 1], S[999, 2])
        printf("{err}run the probes in parts (operators(COV) on fewer files) and the mutants apart (nocov){txt}\n")
        S = S[|1, 1 \ 999, 7|]
        nmax = 0
    }
    else {
        if (nmax > 999 - ncov) {
            printf("{txt}(max() lowered from %g to %g: %g COV probes take ids 1-999 too; nocov frees them)\n", nmax, 999 - ncov, ncov)
            nmax = 999 - ncov
        }
        if (rows(C)) {
            sel = _mg_sample(C, nmax, strtoreal(st_local("seed")), statspath)
            S = C[sel, .]
        }
        else S = J(0, 7, "")
    }
    st_local("mgo_maxeff", strofreal(nmax))
    if (rows(S)) {
        o = order((S[., 1], strofreal(strtoreal(S[., 2]), "%12.0f"), strofreal(strtoreal(S[., 3]), "%12.0f")), (1, 2, 3))
        S = S[o, .]
    }

    // ---- keep statuses, notes and AI rows of an existing manifest ---------
    oldkey = J(0, 1, "")
    oldstat = J(0, 1, "")
    oldnote = J(0, 1, "")
    O = J(0, 10, "")
    if (fileexists(saving)) {
        L = subinstr(cat(saving), char(13), "", .)
        H = J(1, 0, "")
        for (i=1; i<=rows(L); i++) {
            if (strtrim(L[i]) == "" || substr(strltrim(L[i]), 1, 1) == "#") continue
            if (cols(H) == 0) {
                H = strlower(strtrim(_mg_split(L[i], char(9))))
                continue
            }
            ops = _mg_split(L[i], char(9))
            if (cols(ops) < cols(H)) ops = ops, J(1, cols(H) - cols(ops), "")
            cid = _mg_hcol(H, "id")
            cfi = _mg_hcol(H, "file")
            cli = _mg_hcol(H, "line")
            cco = _mg_hcol(H, "col")
            cop = _mg_hcol(H, "op")
            cor = _mg_hcol(H, "orig")
            cre = _mg_hcol(H, "repl")
            cst = _mg_hcol(H, "status")
            cno = _mg_hcol(H, "note")
            ok = (cid && cfi && cli && cco && cop && cor && cre)
            if (!ok) break
            st = (cst ? ops[cst] : "")
            nt = (cno ? ops[cno] : "")
            if (strupper(substr(ops[cop], 1, 2)) == "AI") {
                O = O \ (ops[cid], ops[cfi], ops[cli], ops[cco], (_mg_hcol(H, "len") ? ops[_mg_hcol(H, "len")] : ""), ops[cop], ops[cor], ops[cre], st, nt)
            }
            else if (st != "" || nt != "") {
                oldkey = oldkey \ (ops[cfi] + "|" + ops[cli] + "|" + ops[cco] + "|" + ops[cop] + "|" + ops[cor] + "|" + ops[cre])
                oldstat = oldstat \ st
                oldnote = oldnote \ nt
            }
        }
    }

    // ---- write the manifest ------------------------------------------------
    out = "# stmutate manifest v1, written by mutgen 0.1.5 on " + c("current_date") + " " + c("current_time")
    out = out \ ("# files: " + _mg_join(files, " ") + "; folder: " + dir)
    out = out \ "# status: empty = run; equivalent / skip / tolerated / dead = not run; gap = known test gap, still run"
    out = out \ ("# AI-proposed mutants: op AI..., id 1000 and up; col = find replaces the first match of orig on that line; " + char(92) + "n in repl starts a new line")
    out = out \ ("id" + char(9) + "file" + char(9) + "line" + char(9) + "col" + char(9) + "len" + char(9) + "op" + char(9) + "orig" + char(9) + "repl" + char(9) + "status" + char(9) + "note")
    ncov = 0
    for (i=1; i<=rows(S); i++) {
        key = S[i, 1] + "|" + S[i, 2] + "|" + S[i, 3] + "|" + S[i, 5] + "|" + S[i, 6] + "|" + S[i, 7]
        st = ""
        nt = ""
        for (k=1; k<=rows(oldkey); k++) {
            if (oldkey[k] == key) {
                st = oldstat[k]
                nt = oldnote[k]
                break
            }
        }
        if (S[i, 5] == "COV") ncov++
        out = out \ (strofreal(i) + char(9) + S[i, 1] + char(9) + S[i, 2] + char(9) + S[i, 3] + char(9) + S[i, 4] + char(9) + S[i, 5] + char(9) + S[i, 6] + char(9) + S[i, 7] + char(9) + st + char(9) + nt)
    }
    // rule rows: ids after the sampled ones (an earlier status or note wins)
    if (rows(S) + rows(RQ) > 999) {
        printf("{txt}(%g rule rows beyond id 999 left out)\n", rows(S) + rows(RQ) - 999)
        RQ = (rows(S) < 999 ? RQ[|1, 1 \ 999 - rows(S), 7|] : J(0, 7, ""))
        RE = (rows(RQ) ? RE[|1 \ rows(RQ)|] : J(0, 1, ""))
    }
    for (i=1; i<=rows(RQ); i++) {
        key = RQ[i, 1] + "|" + RQ[i, 2] + "|" + RQ[i, 3] + "|" + RQ[i, 5] + "|" + RQ[i, 6] + "|" + RQ[i, 7]
        st = (RE[i] == "DISP" ? "tolerated" : "equivalent")
        nt = _mg_rulenote(RE[i])
        for (k=1; k<=rows(oldkey); k++) {
            if (oldkey[k] == key) {
                st = oldstat[k]
                nt = oldnote[k]
                break
            }
        }
        out = out \ (strofreal(rows(S) + i) + char(9) + RQ[i, 1] + char(9) + RQ[i, 2] + char(9) + RQ[i, 3] + char(9) + RQ[i, 4] + char(9) + RQ[i, 5] + char(9) + RQ[i, 6] + char(9) + RQ[i, 7] + char(9) + st + char(9) + nt)
    }
    nai = rows(O)
    for (i=1; i<=rows(O); i++) out = out \ _mg_join(O[i, .], char(9))
    _mg_write(saving, out)

    // ---- summary -------------------------------------------------------------
    ops = J(1, 0, "")
    for (i=1; i<=rows(C); i++) if (!anyof(ops, C[i, 5])) ops = ops, C[i, 5]
    for (i=1; i<=rows(RQ); i++) if (!anyof(ops, RQ[i, 5])) ops = ops, RQ[i, 5]
    ops = sort(ops', 1)'
    printf("\n{txt}%-6s %10s %10s %10s\n", "op", "candidates", "in manifest", "by rule")
    for (k=1; k<=cols(ops); k++) {
        printf("{txt}%-6s %10.0g %10.0g %10.0g\n", ops[k], (rows(C) ? sum(C[., 5] :== ops[k]) : 0) + (rows(RQ) ? sum(RQ[., 5] :== ops[k]) : 0), (rows(S) ? sum(S[., 5] :== ops[k]) : 0), (rows(RQ) ? sum(RQ[., 5] :== ops[k]) : 0))
    }
    if (rows(RQ)) {
        printf("{txt}Known-equivalent rules (not sampled; at the end of the manifest, status set; noequiv turns this off):\n")
        tags = ("XMSMATA", "SMPTEMP", "DISP")
        for (k=1; k<=cols(tags); k++) {
            f = tags[k]
            if (sum(RE :== f)) printf("{txt}  %-8s %g\n", f, sum(RE :== f))
        }
    }
    if (nai) printf("{txt}%-6s %10s %10.0g   (kept from the earlier manifest)\n", "AI", "", nai)
    printf("{txt}Manifest: %g generated mutants (%g COV probes) + %g rule rows + %g AI rows written to %s\n", rows(S), ncov, rows(RQ), nai, saving)
    st_local("mgo_n", strofreal(rows(S)))
    st_local("mgo_ncov", strofreal(ncov))
    st_local("mgo_nai", strofreal(nai))
    st_local("mgo_nequiv", strofreal(rows(RQ)))
}

end
