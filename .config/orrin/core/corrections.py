"""
"No, X" right after an action (docs/stage2-plan.md, Stage 0: 5 of 6 real corrections had this shape).

  parse(text)          → ("no", None, None) for a plain "no", ("replace", X, A) for "no, X" / "I said X" / "not that,
                         X" / "not A, B" (A: the words he says were wrong, else None) / "wrong, X"; ("actually", X,
                         None) for "actually X"; or None. Only the words; orrin.py decides whether
                         the previous turn makes it a correction (it acted, recently, and didn't ask a question).
  resolve(prev, X, A)  → the request he meant: A replaced by X when A is in the previous request ("not Iron, Argent");
                         when X is a short value that sounds like words in it ("theme Iren" + "no, Iron"), those words
                         swapped; else X.
  misheard(prev, full) → (heard, meant) when the difference is one short swap of similar-sounding words (a
                         mishearing for core/hearing.py), else None (he changed his mind, or the router was wrong).
Stdlib only, no models.
"""
import difflib
import re

SOUNDALIKE = 0.5           # difflib ratio at or above which two short spans sound alike enough to be a mishearing
MAX_SWAP = 3               # words in a short value

_W = re.compile(r"[a-z0-9']+")
# "No, nothing." / "No, you got it." / "No, thanks.": answers, not corrections (Stage 0: 4 in a month)
NOT_A_FIX = re.compile(r"^(?:nothing|thanks|thank you|that'?s (?:fine|it|all|right|good|ok(?:ay)?|perfect|great)|"
                       r"it'?s (?:fine|ok(?:ay)?|good|right|perfect)|you got it|all good|(?:no )?problem|(?:no )?worries|"
                       r"i'?m (?:good|fine|ok(?:ay)?)|that'?ll do|leave it|never ?mind|don'?t|not now|later|wait|"
                       r"stop|good|fine|ok(?:ay)?|sure|yes|yeah|right|correct|perfect|great|cool)\b")
PLAIN_NO = re.compile(r"^(?:no|nope|no no|nah|wrong|that'?s wrong|that'?s not (?:it|right)|not that(?: one)?|"
                      r"wrong (?:one|thing))$")
_LEAD = r"(?:(?:no|nope|nah)\b[, ]*(?:no\b[, ]*)?|(?:that'?s )?wrong\b[, ]*|not (?:that|this|it)(?: one)?\b[, ]*)"
_SAID = r"(?:i (?:said|meant|asked for|wanted|want)\s+(?:to\s+)?)"
FORMS = [
    re.compile(rf"^{_LEAD}{_SAID}?(?P<x>.+)$"),                  # no, X · no, I said X · not that, X · wrong, X
    re.compile(rf"^{_SAID}(?P<x>.+)$"),                           # I said X
    re.compile(r"^not (?P<a>[\w' ]{1,40}?)[,;]\s*(?:but\s+)?(?P<x>.+)$"),   # not A, B
    re.compile(r"^not (?P<a>[\w' ]{1,40}?) but (?P<x>.+)$"),      # not A but B
    re.compile(rf"^actually[, ]+{_SAID}?(?P<x>.+)$"),             # actually, X (orrin.py: only when X is close to before)
]
TRAIL = re.compile(r"[\s,]*(?:please|instead|then|sir|orrin|selene|thanks|thank you)[.!?]*$")


def words(text):
    return _W.findall(str(text or "").lower())


def _clean(text):
    t = str(text or "").lower().strip()
    t = re.sub(r"[.!?]+$", "", t).strip()
    return re.sub(r"\s+", " ", t)


def parse(text):
    """→ ("no", None, None) | ("replace" | "actually", X, A) | None (see the module doc). The comma after "no" matters: "no, Iron" is a
    correction, "no music" isn't (whisper writes the pause as a comma); without one X needs two words or more."""
    t = _clean(text)
    if not t:
        return None
    if PLAIN_NO.match(t):
        return "no", None, None
    for i, form in enumerate(FORMS):
        m = form.match(t)
        if not m:
            continue
        x = TRAIL.sub("", m.group("x")).strip(" ,;")
        if not x or NOT_A_FIX.match(x) or PLAIN_NO.match(x):
            return None
        if i == 0 and re.match(r"^(?:no|nope|nah)\b", t) and not re.match(r"^(?:no|nope|nah)\s*,", t) \
                and not re.search(_SAID, t) and len(x.split()) < 2:
            return None                               # "no music": not a correction
        a = m.groupdict().get("a")
        return ("replace" if i < 4 else "actually"), x, (a.strip() if a and not re.fullmatch(r"that|this|it", a.strip()) else None)
    return None


def _num(w):
    return w.replace(".", "", 1).isdigit()


def resolve(prev, x, a=None):
    """The request he meant (see the module doc). Numbers swap for numbers ("set the volume to 50" + "no, 60")."""
    pw, xw = words(prev), words(x)
    aw = words(a)
    if aw and pw and xw:
        for i in range(len(pw) - len(aw) + 1):
            if pw[i:i + len(aw)] == aw:
                return " ".join(pw[:i] + xw + pw[i + len(aw):])
    if not pw or not xw or len(xw) > MAX_SWAP:
        return x
    if len(xw) == 1 and _num(xw[0]):
        nums = [i for i, w in enumerate(pw) if _num(w)]
        if len(nums) == 1:
            return " ".join(pw[:nums[0]] + xw + pw[nums[0] + 1:])
        return x
    best, at = 0.0, None
    for n in range(1, min(MAX_SWAP, len(pw)) + 1):
        for i in range(len(pw) - n + 1):
            span = pw[i:i + n]
            if span == xw:
                return prev                           # he repeated part of it: the request stands as it was
            r = difflib.SequenceMatcher(None, " ".join(span), " ".join(xw)).ratio()
            if r > best + 1e-9:
                best, at = r, (i, n)
    if best < SOUNDALIKE or at is None:
        return x
    i, n = at
    return " ".join(pw[:i] + xw + pw[i + n:])


def close(prev, x):
    """X is a short value sounding like part of the previous request (resolve() would swap it in)."""
    return resolve(prev, x) != x


def misheard(prev, full):
    """(heard, meant) when full differs from prev by one short swap of similar-sounding words (no numbers)."""
    a, b = words(prev), words(full)
    ops = [o for o in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes() if o[0] != "equal"]
    if len(ops) != 1 or ops[0][0] != "replace":
        return None
    _, i1, i2, j1, j2 = ops[0]
    h, m = " ".join(a[i1:i2]), " ".join(b[j1:j2])
    if i2 - i1 > MAX_SWAP or j2 - j1 > MAX_SWAP or any(_num(w) for w in a[i1:i2] + b[j1:j2]):
        return None
    if difflib.SequenceMatcher(None, h, m).ratio() < SOUNDALIKE:
        return None
    return h, m
