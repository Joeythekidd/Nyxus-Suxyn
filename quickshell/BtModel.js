.pragma library
// BtModel.js — what the Bluetooth lists SAY about a device (pure: no QML, no I/O). bt-flyout-1204.
//
// Owner, away from home, 2026-12-04: "my bluetooth on here says im still connected to my jbl sound
// system at home which i am not and it isnt bringing any near by devices either ... and its saying my
// smart lights are available again, those are only at home".
//
// What the radio actually said that night (live Quickshell log + a read-only scan): the JBL was
// Connected=false all evening, but every list labelled a paired-and-absent device "Paired" at the top of
// "My devices", which reads as "linked". Nearby devices came from whatever objects BlueZ happened to hold
// (including leftovers of an earlier scan), alphabetical, with no signal and no sign of a scan running.
// (The lamp he saw, Lamp_L705_0006, WAS on the radio, at -94 dBm: someone else's lamp, far away —
// the list just never said "weak signal".)
//
// The rules here are the ones Windows / macOS / GNOME follow:
//   * tr("Connected") only while BlueZ says Device1.Connected; Connecting… / Disconnecting… / Pairing… while
//     those are in flight.
//   * a paired device that is not connected is tr("Not connected") — and tr("Not connected · in range") when the
//     radio heard it during this scan. Never "Paired" / tr("Available") for something that is not here.
//   * "Nearby" lists only unpaired devices the radio heard during THIS scan session (bt-scan.py), named
//     (a MAC or a bare hex id is not a name), strongest signal first, each with its signal in words;
//     weaker than -85 dBm they wait behind "Show N distant devices".
//   * paired devices that are neither connected nor heard do not take a row: they fold into one collapsed
//     "Saved devices · N not nearby" line (main's decision after "JBL none of that", 12-04 01:53).
//   * a device that stops advertising drops out (bt-scan reports it lost: BlueZ removed it, or nothing
//     heard for 35 s).

// qsTr where the QML engine provides it (the shell), the English text where it does not (node tests)
function tr(s) { return (typeof qsTr === "function") ? qsTr(s) : s; }

var MAC = /^([0-9A-F]{2}[-:_]){5}[0-9A-F]{2}$/i;
var HEXID = /^(0x)?[0-9a-f]{8,}$/i;            // "5a0c11e9", "e85c5fa9253e": ids, not names

// Name hygiene matching bt-agent.py:clean_name (PRP-0377 / T-0344): a nearby stranger controls the
// advertised name, so strip C0/C1 controls, line/paragraph breaks, BiDi overrides/isolates,
// zero-width / unseen fillers, piled combining marks, and overlong text before it reaches any UI.
// Uses exact Unicode range tables (0..0x10FFFF) with binary search (no /\p{...}/u or Array.from)
// for 100% parity with bt-agent.py across both Qt 6 QV4 and Node.js.
var NAME_MAX = 60;
var MARKS_MAX = 2;

function _unpackRanges(s) {
    var parts = s.split(","), out = [], prev = 0;
    for (var i = 0; i < parts.length; i += 2) {
        var lo = prev + parseInt(parts[i], 36);
        var hi = lo + parseInt(parts[i + 1], 36);
        out.push(lo, hi);
        prev = hi;
    }
    return out;
}

function _inRanges(arr, cp) {
    var lo = 0, hi = (arr.length >> 1) - 1;
    while (lo <= hi) {
        var mid = (lo + hi) >> 1;
        var a = arr[mid << 1], b = arr[(mid << 1) + 1];
        if (cp < a) hi = mid - 1;
        else if (cp > b) lo = mid + 1;
        else return true;
    }
    return false;
}

// Generated from Python unicodedata matching bt-agent.py:is_blank, Mn/Me, Mc, and L/S (>0x02ff).
var _R_BLANK = _unpackRanges(
    "0,w,2n,x,d,0,iq,0,j5,5,n,0,5d,0,1e,0,ap,1,29,0,1od,1,10g,0,8k,1,2e,4,1kh,f,p,7,1c,g,1ht,0,1kw,0,9w,0,wws,6in," +
    "16o,0,4h,0,28,b,3b6,0,g,0,6zn,f,2,1,qxq,3,440,7,h406,35r,1bep,1ekd,3,1ekd"
);
var _R_NON_MC_MARK = _unpackRanges(
    "lc,33,7o,6,7c,18,2,0,2,1,2,1,2,0,21,a,1d,k,h,0,2u,6,3,5,3,1,2,3,10,0,v,q,2k,a,1n,8,a,0,p,3,2,8,2,2,2,4,18,2," +
    "1o,8,17,n,2,v,1k,0,2,0,5,7,5,0,4,6,b,1,u,0,1n,0,5,3,9,0,l,1,r,0,3,1,1m,0,5,1,5,1,3,2,4,0,v,1,4,0,c,1,1m,0,5," +
    "4,2,1,5,0,l,1,n,5,2,0,1n,0,3,0,2,3,9,0,8,1,c,1,v,0,1q,0,d,0,1f,0,4,0,1k,0,2,2,6,2,2,3,8,1,c,1,u,0,1n,0,3,0,7," +
    "0,6,1,l,1,t,1,1m,1,5,3,9,0,l,1,u,0,21,0,8,2,2,0,2j,0,3,6,d,7,2r,0,3,8,c,6,22,1,s,0,2,0,2,0,1k,d,2,4,2,1,6,a," +
    "2,z,a,0,2v,3,2,5,2,1,3,1,q,1,5,2,h,3,e,0,3,1,7,0,g,0,jk,2,qb,2,u,1,v,1,v,1,1t,1,2,6,9,0,3,a,a,0,1a,2,2,0,3a," +
    "1,z,0,3b,2,5,1,a,0,7,2,64,1,3,0,1n,0,2,6,2,0,2,0,3,7,7,9,3,0,1d,u,1e,3,1d,0,2,4,2,0,6,0,15,8,d,1,x,3,3,1,2,2," +
    "1l,0,2,1,4,0,2,2,1n,7,3,1,49,2,2,c,2,6,5,0,7,0,4,1,5j,1r,k1,w,2db,2,3y,0,2p,v,ff,3,30,1,n9x,3,2,9,x,1,29,1," +
    "7l,0,4,0,5,0,q,1,6,0,48,1,r,h,e,0,13,7,q,a,1b,2,1d,0,3,3,3,1,14,0,1w,5,3,1,3,1,d,0,9,0,1c,0,1g,0,2,2,3,1,6,1," +
    "2,0,17,1,9,0,6n,0,3,0,5,0,fn5,0,ki,f,h,f,r2,0,6b,0,46,4,1af,2,2,1,6,3,15,2,5,0,4m,1,fy,3,1u,4,8u,1,28,3,1z,a," +
    "1e,3,3g,0,1j,e,16,0,3,1,b,2,1e,3,3,1,8,0,1q,2,11,4,2,7,1r,0,d,1,1h,8,b,3,3,0,2o,2,3,0,2,1,7,0,3,0,4e,0,4,7,m," +
    "1,1m,1,4,0,12,6,4,4,1z,5,e,0,2,0,2,0,f,1,2e,7,3,2,2,0,o,0,2d,5,2,0,5,1,2,1,6n,3,7,1,2,1,s,1,2e,7,3,0,2,1,2z," +
    "0,2,0,3,5,2,0,2u,0,2,0,3,3,2,4,78,8,2,1,75,1,2,0,5,0,41,3,3,1,5,0,x,9,15,5,3,3,9,0,a,5,3,2,1b,c,2,1,bb,6,2,5," +
    "2,0,2b,l,3,6,2,1,2,1,3f,5,4,0,2,1,2,6,2,0,21,1,4,0,2,0,9o,1,c,1,1h,4,6,0,2,0,o,0,44m,0,7,e,8uh,b,4,2,1xd,4," +
    "1o,6,t5,0,1s,3,2a,0,f5l,1,3mq,19,3,m,f5,2,i,7,3,6,v,3,45,2,1j0,1i,5,1d,9,0,f,0,n,4,2,e,11t,6,2,g,3,6,2,1,2,4," +
    "2t,0,4h,6,ag,0,1q,3,e5,3,73,1,kh,6,32,6,gzhy,6n"
);
var _R_MC_MARK = _unpackRanges(
    "1s3,0,1k,0,3,2,9,3,2,1,1f,1,1n,2,7,1,3,1,b,0,18,0,1n,2,1v,0,1n,2,9,0,2,1,1i,1,1n,0,2,0,7,1,3,1,b,0,2v,1,2,1," +
    "4,2,2,2,b,0,16,2,1q,3,1q,1,1n,0,2,4,3,1,2,1,a,1,t,0,f,1,1n,2,6,2,2,2,b,0,17,1,24,2,7,7,j,1,97,1,1s,0,4s,1,5," +
    "0,7,0,3,1,q,1,b,2,3,6,m,1,3,5,3,0,b,2,1a1,0,v,0,3m,0,8,7,2,1,9n,3,3,2,5,1,2,5,69,1,1n,0,2,0,a,0,2,1,9,5,42,0," +
    "1d,0,6,0,2,4,2,1,1q,0,v,0,5,1,3,0,1p,0,3,2,2,0,4,1,1d,7,9,1,4s,0,m,0,3sn,1,np0,1,3,0,2h,1,1f,f,3z,1,1c,0,1d," +
    "1,5,1,3,2,33,1,3,1,p,0,1a,0,2,0,32,0,3,1,6,0,6m,1,2,1,2,1,2,0,jro,0,2,0,3k,0,1a,2,5,1,38,0,p,1,1o,0,1d,2,a,1," +
    "e,0,2m,2,4,1,2,0,4r,2,w,1,1n,1,2,3,3,1,3,2,a,0,b,1,2d,2,8,0,3,0,2,3,2,1,2,0,2u,2,9,1,4,0,2z,2,7,0,2,3,3,0,6m," +
    "2,7,3,3,0,36,2,9,1,2,0,32,0,2,1,7,0,2w,0,2,1,5,0,7a,2,a,0,6w,5,2,1,5,0,3,0,2,0,3z,2,9,3,5,0,2d,0,u,1,1r,0,bc," +
    "0,f,0,2z,0,8,0,3,0,5y,4,5,1,2,0,9r,1,d,0,1d,1,9,1,2,0,d0p,2,2sl,1i,2x,1,j90,1,7,5"
);
var _R_LS = _unpackRanges(
    "og,7,3,3,2,0,5,2,2,2,2,0,2,j,2,67,8,4l,2,11,3,0,7,14,5,2,1t,q,5,3,k,2,3,0,3,1,h,16,10,1,2,2q,2,0,9,0,7,1,3,0," +
    "5,1,b,5,h,0,2,t,u,2g,c,0,p,w,a,2,4,0,4,n,5,0,a,0,4,0,o,o,8,a,6,u,i,15,1n,1h,4,0,j,0,8,9,g,f,5,7,3,1,3,l,2,6," +
    "2,0,4,3,4,0,h,0,e,1,2,2,f,3,7,2,9,5,5,1,3,l,2,6,2,1,2,1,2,1,w,3,2,0,k,2,h,8,2,2,2,l,2,6,2,1,2,4,4,0,j,0,g,1," +
    "g,0,8,0,c,7,3,1,3,l,2,6,2,1,2,4,4,0,v,1,2,2,f,1,i,0,2,5,4,2,2,3,4,1,2,0,2,1,4,1,4,2,4,b,n,0,z,7,b,7,2,2,2,m," +
    "2,f,4,0,r,2,3,0,3,1,u,1,5,7,2,2,2,m,2,9,2,4,4,0,w,1,2,1,g,1,i,8,2,2,2,14,3,0,h,1,5,2,9,2,o,6,6,h,4,n,2,8,2,0," +
    "3,6,1n,1b,2,1,c,7,1n,1,2,0,2,4,2,n,2,0,2,9,2,1,a,0,3,4,2,0,m,3,x,3,g,0,2,2,3,5,l,0,2,0,2,0,8,7,2,z,s,4,1e,7," +
    "2,5,2,1,6,3,14,16,l,0,h,5,5,3,4,0,4,1,8,2,5,c,d,0,g,13,2,0,6,0,3,16,2,2q,3,6f,2,3,3,6,2,0,2,3,3,14,2,3,3,w,2," +
    "3,3,6,2,0,2,3,3,e,2,1k,2,3,3,1u,12,p,7,2d,3,5,4,h8,2,g,2,p,6,22,7,7,8,h,e,i,f,h,f,c,2,2,g,1f,10,0,4,1,1w,2g," +
    "8,4,3,x,2,0,6,1x,b,u,y,0,g,t,3,4,c,17,5,p,l,1k,a,1g,2b,0,2m,1a,i,7,l,9,a,8,7,t,e,1,b,17,r,z,16,2,b,z,3,a,6," +
    "16,3,2,16,3,2,5,2,1,4,0,6,5b,1t,7p,3,5,3,11,3,5,3,7,2,0,2,0,2,0,2,u,3,1g,2,e,2,d,3,5,2,i,3,2,2,8,1y,0,e,0,v," +
    "0,9,2,3,0,b,2,4,c,4,w,1s,27,1g,1,6,1,5,af,5,s,3,72,n,a,2a,25,n,h3,19,1c,3,u,b,f,2,ap,n,1q,5,v,3,ad,3,v,2,9j," +
    "4,1,d,11,2,0,6,0,3,1j,8,0,h,m,a,6,2,6,2,6,2,6,2,6,2,6,2,6,2,6,29,0,x,1,1b,p,2,2g,d,5x,r,f,5,2,c,1,d,0,h,6,4," +
    "1,2,1,2,2d,5,4,2,2h,2,3,6,16,2,1e,2,15,2,1,5,27,a,1b,c,t,9,0,g,v,b,12,g,mh8,4,1i,a,19,3,7g,4,f,b,1,l,1a,h,u," +
    "3,1x,r,5p,3,1,2,0,2,7,m,f,2,2,2,3,2,m,6,3,b,3,7,1f,f,1d,1r,5,4,0,2,1,c,r,b,m,q,s,8,1a,t,0,h,4,2,9,b,4,2,14,o," +
    "2,2,7,l,q,4,1d,2,0,4,1,3,4,3,0,2,0,p,2,3,a,8,2,d,5,3,5,3,5,a,6,2,6,2,1n,5,36,u,8mb,d,m,5,1c,6it,a5,3,2x,13,6," +
    "d,4,6,0,2,n,2,4,2,0,2,1,2,1,2,3g,h,a2,3,27,3,1h,8,0,x,f,2r,0,2,2,3,0,7,4,2,3q,8,0,7,0,h,2,3,p,4,0,2,q,2,0,2," +
    "0,8,1l,2,t,4,5,3,5,3,5,3,2,4,6,2,6,e,1,3,b,2,p,2,i,2,1,2,e,3,d,z,3e,1p,8,1m,g,3,2,2,c,4,0,1c,18,3o,s,4,1c,1c," +
    "v,e,j,2,7,7,11,b,t,3,z,5,7,1d,4d,j,z,5,z,5,13,9,1f,d,a,2,e,2,6,2,1,2,a,2,e,2,6,2,1,4,1f,d,8m,a,l,b,7,p,5,2," +
    "15,2,8,1y,5,3,0,2,17,2,1,4,0,3,m,b,o,8,u,1u,i,2,1,b,l,b,p,1z,1j,7,1,1t,0,g,3,2,2,2,s,17,s,4,s,10,10,s,1h,b,l," +
    "b,i,e,h,33,20,1k,1e,e,1e,e,z,13,r,a,m,9,1,6p,15,7,1,h,2,1o,s,b,0,9,l,17,h,1b,k,s,m,d,1g,1m,1,3,0,e,18,x,o,r," +
    "z,u,0,3,0,9,y,4,0,d,1b,f,3,m,0,2,0,10,h,2,o,k,1,1s,6,2,0,2,3,2,e,2,9,8,1a,13,7,3,1,3,l,2,6,2,1,2,4,4,0,j,0,d," +
    "4,v,9,2,0,3,0,2,11,2,0,q,0,2,0,19,1g,j,3,l,2,v,1b,l,1,2,0,55,1a,16,3,11,1b,l,0,1o,16,e,0,20,q,11,7,56,17,39," +
    "1r,w,7,3,0,3,7,2,1,2,n,g,0,2,0,2n,7,3,12,h,0,2,0,t,0,b,13,8,0,m,0,c,19,k,0,j,20,5k,w,w,8,2,10,i,0,1e,t,35,6," +
    "2,1,2,11,m,0,q,5,2,1,2,v,f,0,94,i,g,0,2,c,2,x,3h,0,11,s,f,pl,6f,5f,219,2o,g,tr,k,3,q,32y,6,g6,5a2,t,1cz,fs,8," +
    "u,i,26,i,t,j,1b,d,7,2,0,u,k,6,i,c1,18,5w,1r,3l,22,6,0,1v,c,1t,1,2,0,t,4qf,9,yd,16,9,6w8,3,2,6,2,1,2,82,g,0,u," +
    "2,3,0,f,3,9,az,1s5,2y,6,c,4,8,8,9,3,0,31g,6n,h,c3,4d,37,1p,6t,b,12,3,1n,6,2,n,1,8,t,5,1o,m,1t,4,0,57,2e,4q," +
    "2c,2,1y,2,1,3,0,3,1,3,3,2,b,2,0,2,6,2,1s,2,3,3,7,2,6,2,r,2,3,2,4,2,0,4,6,2,9f,3,83,1h,e7,1k,3,1f,7,2,d,2,1," +
    "vu,u,7,5,7a,1p,43,18,b,6,h,1,8x,t,j,17,k,0,cx,r,6d,t,3,0,ds,6,2,3,2,1,2,e,2,5g,1o,1v,8,0,o1,0,4,0,3i,0,5u,3," +
    "2,q,2,1,2,0,3,0,2,9,2,3,2,0,2,0,7,0,5,0,2,0,2,0,2,2,2,1,2,0,3,0,2,0,2,0,2,0,2,0,2,1,2,0,3,3,2,6,2,3,2,3,2,0," +
    "2,9,2,g,6,2,2,4,2,g,1h,1,7j,17,5,2r,d,e,3,e,2,e,2,10,o,4g,1l,s,e,17,5,8,8,1,f,5,4b,rb,5,g,4,c,4,3a,5,2m,7,b," +
    "5,0,g,b,5,1j,9,9,7,13,9,t,3,b,5,1,1r,9f,d,d,3,c,4,9,6,1j,8,e,3,a,7,8,8,42,2,2j,sx,wyn,x,37d,7,65,3,4g1,f,5rk," +
    "g,h9,1wj,f1,15v,3t6,6,38f"
);

function _isJoiner(cp) { return cp === 0x200c || cp === 0x200d; }
function _isBlank(cp) { return _inRanges(_R_BLANK, cp); }
function _isNonMcMark(cp) { return _inRanges(_R_NON_MC_MARK, cp); }
function _isMcMark(cp) { return _inRanges(_R_MC_MARK, cp); }
function _isMark(cp) { return _isNonMcMark(cp) || _isMcMark(cp); }

function _joins(a, c, b) {
    return _isJoiner(c) && a > 0x02ff && b > 0x02ff && !_isBlank(a) && _inRanges(_R_LS, b);
}

function _toCodePoints(str) {
    var out = [];
    for (var i = 0; i < str.length; ) {
        var cp = str.codePointAt(i);
        out.push(cp);
        i += cp > 0xffff ? 2 : 1;
    }
    return out;
}

function _fromCodePoints(cps) {
    var out = "";
    for (var i = 0; i < cps.length; i++)
        out += String.fromCodePoint(cps[i]);
    return out;
}

function _letters(cps) {
    var parts = [], flag = false;
    for (var i = 0; i < cps.length; i++) {
        var cp = cps[i];
        var half = cp >= 0x1f1e6 && cp <= 0x1f1ff;
        var prev = parts.length ? parts[parts.length - 1] : null;
        if (prev && (_isMark(cp) || _isJoiner(cp) || _isJoiner(prev[prev.length - 1])
                     || (cp >= 0x1f3fb && cp <= 0x1f3ff) || (cp >= 0x1160 && cp <= 0x11ff)
                     || (half && flag))) {
            prev.push(cp);
            flag = false;
        } else {
            parts.push([cp]);
            flag = half;
        }
    }
    return parts;
}

// A label a person could recognise, or "" for noise (BlueZ's Alias falls back to the address).
function cleanName(s) {
    if (s === undefined || s === null)
        return "";
    var raw = _toCodePoints(String(s));
    var kept = [], marks = 0, lastSpace = true;
    for (var i = 0; i < raw.length; i++) {
        var cp = raw[i];
        if (_isBlank(cp) && !(i > 0 && i < raw.length - 1 && _joins(raw[i - 1], cp, raw[i + 1])))
            cp = 0x20;
        if (cp === 0x20) {
            marks = 0;
            if (!lastSpace) {
                kept.push(0x20);
                lastSpace = true;
            }
            continue;
        }
        if (!_isMark(cp)) {
            marks = 0;
        } else if (_isNonMcMark(cp)) {
            marks += 1;
            if (marks > MARKS_MAX)
                continue;
        }
        kept.push(cp);
        lastSpace = false;
    }
    if (kept.length && kept[kept.length - 1] === 0x20)
        kept.pop();
    if (!kept.length)
        return "";
    var hasVisible = false;
    for (var k = 0; k < kept.length; k++) {
        if (kept[k] !== 0x20 && !_isMark(kept[k]) && !_isJoiner(kept[k])) {
            hasVisible = true;
            break;
        }
    }
    if (!hasVisible)
        return "";
    var name = _fromCodePoints(kept);
    if (MAC.test(name) || HEXID.test(name))
        return "";
    if (kept.length <= NAME_MAX)
        return name;
    var parts = _letters(kept);
    var cut = [];
    for (var p = 0; p < parts.length; p++) {
        if (cut.length + parts[p].length > NAME_MAX - 1)
            break;
        for (var j = 0; j < parts[p].length; j++)
            cut.push(parts[p][j]);
    }
    if (!cut.length)
        cut = kept.slice(0, NAME_MAX - 1);
    while (cut.length && (cut[cut.length - 1] === 0x20 || _isJoiner(cut[cut.length - 1])))
        cut.pop();
    return _fromCodePoints(cut) + "\u2026";
}

// d: anything with name / alias / deviceName (Quickshell: name = Alias, deviceName = Name)
function label(d) {
    if (!d)
        return "";
    return cleanName(d.alias) || cleanName(d.name) || cleanName(d.deviceName) || "";
}

// RSSI (dBm) -> { bars 0..4, word }. Thresholds as the common OS meters use them for Bluetooth.
function signal(rssi) {
    if (rssi === undefined || rssi === null || !isFinite(Number(rssi)) || Number(rssi) === 0)
        return { bars: 0, word: "" };
    var r = Number(rssi);
    if (r >= -60) return { bars: 4, word: tr("Strong signal") };
    if (r >= -72) return { bars: 3, word: tr("Good signal") };
    if (r >= -85) return { bars: 2, word: tr("Fair signal") };
    return { bars: 1, word: tr("Weak signal") };
}

// A failed operation, in words a person can act on (BlueZ's error names / messages -> why).
// short: for a row whose actions leave little room (the opened Saved devices list) — the why alone
function failWord(kind, err, short) {
    var e = String(err || "");
    var what = kind === "pair" ? tr("Couldn't pair") : kind === "disconnect" ? tr("Couldn't disconnect") : tr("Couldn't connect");
    if (/paired; connect/.test(e)) return tr("Paired · couldn't connect yet");
    if (/page-timeout|Page Timeout|HostDown|Host is down|ConnectionAttemptFailed|NotAvailable/i.test(e))
        return short ? tr("Not in range or switched off") : what + " · " + tr("not in range or switched off");
    if (/Canceled|Cancelled/i.test(e)) return tr("Pairing cancelled");
    if (/Rejected/i.test(e)) return tr("Pairing refused");
    if (/AuthenticationTimeout|NoReply|Timeout/i.test(e)) return what + " · " + tr("the device didn't answer");
    if (/AuthenticationFailed/i.test(e)) return what + " · " + tr("the code didn't match");
    if (/InProgress|AlreadyExists/i.test(e)) return tr("Already in progress");
    return what;
}

// i: { connected, paired, pairing, connecting, disconnecting, rssi (null = not heard this scan),
//      recent (was connected while this list was open), failed: { kind, err } | null }
function stateWord(i, short) {
    if (!i)
        return "";
    if (i.pairing) return tr("Pairing…");
    if (i.disconnecting) return tr("Disconnecting…");
    if (i.connecting) return tr("Connecting…");
    if (i.connected) return tr("Connected");
    if (i.failed) return failWord(i.failed.kind, i.failed.err, short);
    var heard = i.rssi !== undefined && i.rssi !== null;
    // a paired device the radio does not hear is "Not nearby" (owner, away from home);
    // one he just disconnected here is plainly "Not connected"
    if (i.paired) return heard ? tr("Not connected · in range") : (i.recent ? tr("Not connected") : tr("Not nearby"));
    var s = signal(i.rssi);
    return s.word ? tr("Available") + " · " + s.word.toLowerCase() : tr("Available");
}

// weaker than this a device is "distant": a neighbour's lamp through two walls (Lamp_L705_0006 at
// -94 dBm read as if it were his). Shown only behind "Show N distant devices".
var DISTANT = -85;

// items: [{ key, label, connected, paired, pairing, connecting, disconnecting, rssi, recent }]
// -> { mine:    paired (or connected) devices that are HERE: connected, heard this scan, or connected
//               while this list was open — connected first, then heard by signal, then A-Z
//      saved:   paired devices not connected and not heard ("Saved devices · N not nearby", collapsed), A-Z
//      nearby:  unpaired, named, heard this scan at DISTANT or stronger: strongest first, then A-Z
//      distant: unpaired, named, heard this scan but weaker than DISTANT: strongest first }
// A saved device being connected stays in saved until it IS connected (rows do not jump under the
// pointer); a device being paired stays where it was tapped.
function split(items) {
    var mine = [], saved = [], nearby = [], distant = [];
    function rs(x) { return (x.rssi === undefined || x.rssi === null) ? -999 : Number(x.rssi); }
    for (var n = 0; n < items.length; n++) {
        var it = items[n];
        if (!it || !it.label)
            continue;
        var heard = rs(it) > -999;
        var linked = it.connected && !it.pairing;
        if (it.paired) {
            if (linked || heard || it.recent) mine.push(it);
            else saved.push(it);
        } else if (linked) {
            mine.push(it);
        } else if (heard) {
            if (rs(it) < DISTANT) distant.push(it);
            else nearby.push(it);
        } else if (it.pairing) {
            nearby.push(it);
        }
    }
    function byName(a, b) { return String(a.label).localeCompare(String(b.label)); }
    // rows do not jump while something is IN FLIGHT: a tap on JBL made it "Connecting…" and sorted it to the
    // top, the Keyboard row slid under the pointer and the second tap disconnected it (fence run C,
    // 2026-12-04). Only a real Connected (the outcome) moves a row; Connecting… stays where it was tapped.
    function rank(x) {
        var linked = x.connected && !x.connecting;
        return linked ? 0 : (rs(x) > -999 || x.connecting ? 1 : 2);
    }
    mine.sort(function (a, b) {
        var ra = rank(a), rb = rank(b);
        if (ra !== rb) return ra - rb;
        if (ra === 1 && rs(a) !== rs(b)) return rs(b) - rs(a);
        return byName(a, b);
    });
    function strongest(a, b) {
        if (rs(a) !== rs(b)) return rs(b) - rs(a);
        return byName(a, b);
    }
    saved.sort(byName);
    nearby.sort(strongest);
    distant.sort(strongest);
    return { mine: mine, saved: saved, nearby: nearby, distant: distant };
}

// The headline under "Bluetooth": what is connected, else whether we are looking.
function headline(on, connectedNames, scanning) {
    if (!on) return tr("Off");
    if (connectedNames.length === 1) return tr("Connected") + " · " + connectedNames[0];
    if (connectedNames.length > 1) return tr("%1 devices connected").replace("%1", connectedNames.length);
    return scanning ? tr("On · nothing connected · searching…") : tr("On · nothing connected");
}
