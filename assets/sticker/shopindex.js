.pragma library

// O(1) row lookup by pack id for the Sticker Shop list: scanning the model with value(i) copies every row it looks at,
// which made each arriving preview / progress event cost a full pass over a long catalog.

var map = {};
var valid = false;
var count = -1;

function rebuild(model) {
    var m = {};
    var n = model.size();
    for (var i = 0; i < n; i++) {
        var r = model.value(i);
        var id = r ? String(r.id || "") : "";
        if (id.length > 0 && m[id] === undefined) m[id] = i;
    }
    map = m;
    count = n;
    valid = true;
}

// Call after the model's content was replaced (clear + append).
function invalidate() { valid = false; }

// { i, row } for the pack `id` in `model`, or null.
function find(model, id) {
    if (!id || id.length === 0) return null;
    if (!valid || count !== model.size()) rebuild(model);
    var i = map[id];
    if (i === undefined) return null;
    var r = model.value(i);
    if (r && String(r.id) === id) return { i: i, row: r };
    rebuild(model);
    i = map[id];
    if (i === undefined) return null;
    r = model.value(i);
    return (r && String(r.id) === id) ? { i: i, row: r } : null;
}
