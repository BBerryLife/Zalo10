.pragma library

// Formatting helpers shared by the Chats and Groups tabs.

function formatTime(timestamp) {
    if (!timestamp || timestamp === "") return "";
    var date = new Date(timestamp * 1);
    var now  = new Date();
    if (date.toDateString() === now.toDateString()) {
        var h = date.getHours(), m = date.getMinutes();
        var ampm = h >= 12 ? "PM" : "AM";
        h = h % 12 || 12;
        return h + ":" + (m < 10 ? "0" : "") + m + " " + ampm;
    }
    if ((now - date) < 7 * 24 * 60 * 60 * 1000) {
        return ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][date.getDay()];
    }
    var mon = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][date.getMonth()];
    return mon + " " + date.getDate();
}

function extractFileName(content) {
    var c = content || "";
    if (c.length === 0 || c.charCodeAt(0) !== 123) return "";
    var key = '"fileName":"';
    var si = c.indexOf(key);
    if (si < 0) return "";
    si += key.length;
    var ei = si;
    while (ei < c.length) {
        var code = c.charCodeAt(ei);
        if (code === 92) { ei += 2; continue; }
        if (code === 34) break;
        ei++;
    }
    return c.substring(si, ei);
}
