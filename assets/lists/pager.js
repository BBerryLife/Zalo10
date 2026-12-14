.pragma library

// Scroll-driven paging for the Contacts / Invites tabs, and an O(1) row lookup for the Shop.
//
// A list with thousands of rows must not be copied into its ArrayDataModel at once: every row costs a model entry,
// and `property variant` holders hand out a full copy of their array on every read. The full list lives here, in a
// plain JS array (no copies), and the tab moves the next page into the model when the user scrolls near its end.
// Search runs over the full list, so a row that is not paged in yet is still found.
//
// This is a .pragma library: one instance shared by every importing file, so each list uses its own `name`.

var stores = {};

function get(name) {
    var s = stores[name];
    if (!s) {
        s = { rows: [], pos: 0, keys: ["threadId", "uid"], nameKeys: ["name", "displayName"], idx: null, low: null };
        stores[name] = s;
    }
    return s;
}

function keyOf(s, r) {
    if (!r) return "";
    for (var i = 0; i < s.keys.length; i++) {
        var v = r[s.keys[i]];
        if (v !== undefined && v !== null && String(v).length > 0) return String(v);
    }
    return "";
}

// Replace the list with a copy of `rows` (writes into a list handed over by a C++ signal can silently no-op on this
// runtime, and patch() writes into the stored rows). keys / nameKeys (optional) say which fields hold the row id /
// the searchable name.
function set(name, rows, keys, nameKeys) {
    var s = get(name);
    var src = rows || [];
    var out = new Array(src.length);
    for (var i = 0; i < src.length; i++) {
        var c = {};
        var r = src[i];
        for (var f in r) c[f] = r[f];
        out[i] = c;
    }
    s.rows = out;
    s.pos = 0;
    s.idx = null;
    s.low = null;
    if (keys) s.keys = keys;
    if (nameKeys) s.nameKeys = nameKeys;
}

// Same, for rows that already are this module's own (the result of filter()): kept by reference, no copy.
function setShared(name, rows) {
    var s = get(name);
    s.rows = rows || [];
    s.pos = 0;
    s.idx = null;
    s.low = null;
}

function clear(name) { set(name, []); }

// Rows in the whole list / rows not handed out yet.
function size(name) { return get(name).rows.length; }
function remaining(name) { var s = get(name); return s.rows.length - s.pos; }

// The next n rows (and mark them as handed out).
function take(name, n) {
    var s = get(name);
    var end = Math.min(s.rows.length, s.pos + n);
    var out = s.rows.slice(s.pos, end);
    s.pos = end;
    return out;
}

// The rows whose name contains q (lower case). The lower-cased names are built once per list.
function filter(name, q) {
    var s = get(name);
    if (!s.low) {
        var low = new Array(s.rows.length);
        for (var i = 0; i < s.rows.length; i++) {
            var r = s.rows[i], n = "";
            for (var k = 0; k < s.nameKeys.length && n.length === 0; k++) n = r[s.nameKeys[k]] || "";
            low[i] = String(n).toLowerCase();
        }
        s.low = low;
    }
    var hits = [];
    for (var j = 0; j < s.rows.length; j++) {
        if (s.low[j].indexOf(q) !== -1) hits.push(s.rows[j]);
    }
    return hits;
}

function index(s) {
    if (!s.idx) {
        var m = {};
        for (var i = 0; i < s.rows.length; i++) {
            var k = keyOf(s, s.rows[i]);
            if (k.length > 0 && m[k] === undefined) m[k] = i;
        }
        s.idx = m;
    }
    return s.idx;
}

// Set fields on the stored row of `id` (rows that are not in the model yet get their data when they are paged in).
// Returns true when the row exists in the list.
function patch(name, id, fields) {
    var s = get(name);
    var i = index(s)[id];
    if (i === undefined) return false;
    var r = s.rows[i];
    for (var f in fields) r[f] = fields[f];
    if (s.low && fields.name !== undefined) s.low = null;
    return true;
}

// The stored row of `id`, or null.
function row(name, id) {
    var s = get(name);
    var i = index(s)[id];
    return (i === undefined) ? null : s.rows[i];
}

// Take the row of `id` out of the list. Returns true when it was there.
function removeById(name, id) {
    var s = get(name);
    var i = index(s)[id];
    if (i === undefined) return false;
    s.rows.splice(i, 1);
    if (i < s.pos) s.pos--;
    s.idx = null;
    s.low = null;
    return true;
}

// Every row of the list (the array itself, not a copy).
function all(name) { return get(name).rows; }

// Row lookup in a model by a field of the row (like avatarhub.find, which keys on threadId / uid only): the
// row of `id` in `model` (an ArrayDataModel). Returns { i, row } or null. `row` is the copy read to verify the hit.
var finds = {};

function findBy(name, model, id, field) {
    if (!id || id.length === 0) return null;
    var ix = finds[name];
    if (!ix) { ix = { map: {}, valid: false, size: -1 }; finds[name] = ix; }
    if (ix.valid && ix.size !== model.size()) ix.valid = false;
    if (!ix.valid) rebuildFind(ix, model, field);
    var i = ix.map[id];
    if (i === undefined) return null;
    var r = model.value(i);
    if (r && String(r[field]) === id) return { i: i, row: r };
    rebuildFind(ix, model, field);
    i = ix.map[id];
    if (i === undefined) return null;
    r = model.value(i);
    return (r && String(r[field]) === id) ? { i: i, row: r } : null;
}

function rebuildFind(ix, model, field) {
    var map = {};
    var n = model.size();
    for (var k = 0; k < n; k++) {
        var r = model.value(k);
        var key = r ? String(r[field] || "") : "";
        if (key.length > 0 && map[key] === undefined) map[key] = k;
    }
    ix.map = map;
    ix.size = n;
    ix.valid = true;
}

// Call after the model's MEMBERSHIP changed behind findBy's back (clear / append / remove with the same size).
function invalidateFind(name) {
    var ix = finds[name];
    if (ix) ix.valid = false;
}
