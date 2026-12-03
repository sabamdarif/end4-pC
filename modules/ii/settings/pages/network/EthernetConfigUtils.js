.pragma library

function isValidIpv4(ip) {
    const s = String(ip ?? "").trim();
    if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(s))
        return false;
    const parts = s.split(".");
    for (const part of parts) {
        if (part.length > 1 && part.startsWith("0"))
            return false;
        const n = Number(part);
        if (!Number.isInteger(n) || n < 0 || n > 255)
            return false;
    }
    return true;
}

function prefixToNetmask(prefix) {
    const p = Number(prefix);
    if (!Number.isInteger(p) || p < 0 || p > 32)
        return "";
    const mask = p === 0 ? 0 : ((0xffffffff << (32 - p)) >>> 0);
    return [
        (mask >>> 24) & 255,
        (mask >>> 16) & 255,
        (mask >>> 8) & 255,
        mask & 255
    ].join(".");
}

function netmaskToPrefix(mask) {
    const s = String(mask ?? "").trim();
    if (s === "")
        return -1;
    const prefixStr = s.startsWith("/") ? s.slice(1) : s;
    if (/^\d{1,2}$/.test(prefixStr)) {
        const p = Number(prefixStr);
        return (p >= 0 && p <= 32) ? p : -1;
    }
    if (!isValidIpv4(s))
        return -1;
    const parts = s.split(".").map(Number);
    const num = (((parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]) >>> 0);
    if (num === 0)
        return 0;
    const inv = (~num) >>> 0;
    if ((inv & (inv + 1)) !== 0)
        return -1;
    let prefix = 0;
    let bit = 0x80000000;
    while (bit !== 0 && (num & bit) !== 0) {
        prefix++;
        bit = (bit >>> 1) >>> 0;
    }
    return prefix;
}

function isValidIpv6(ip) {
    let s = String(ip ?? "").trim();
    if (s === "")
        return false;
    const zoneIdx = s.indexOf("%");
    if (zoneIdx >= 0) {
        const zone = s.slice(zoneIdx + 1);
        if (!/^[A-Za-z0-9_.-]+$/.test(zone))
            return false;
        s = s.slice(0, zoneIdx);
    }
    if (s === "::")
        return true;
    const doubleColonParts = s.split("::");
    if (doubleColonParts.length > 2)
        return false;

    const validateSide = (side, allowIpv4Tail) => {
        if (side === "")
            return { ok: true, count: 0 };
        const groups = side.split(":");
        let count = 0;
        for (let i = 0; i < groups.length; i++) {
            const g = groups[i];
            if (g === "")
                return { ok: false, count: 0 };
            if (allowIpv4Tail && i === groups.length - 1 && g.includes(".")) {
                if (!isValidIpv4(g))
                    return { ok: false, count: 0 };
                count += 2;
            } else if (/^[0-9a-fA-F]{1,4}$/.test(g)) {
                count += 1;
            } else {
                return { ok: false, count: 0 };
            }
        }
        return { ok: true, count };
    };

    if (doubleColonParts.length === 2) {
        const left = validateSide(doubleColonParts[0], false);
        const right = validateSide(doubleColonParts[1], true);
        return left.ok && right.ok && (left.count + right.count) < 8;
    }
    const whole = validateSide(s, true);
    return whole.ok && whole.count === 8;
}

function parseIpv4Addresses(raw, gateway) {
    const s = String(raw ?? "").trim();
    const gw = String(gateway ?? "").trim();
    if (s === "")
        return [];
    const items = s.split(/[,;]/).map(item => item.trim()).filter(Boolean);
    return items.map((entry, idx) => {
        const slash = entry.indexOf("/");
        const addr = slash >= 0 ? entry.slice(0, slash).trim() : entry;
        const prefix = slash >= 0 ? netmaskToPrefix(entry.slice(slash + 1).trim()) : 24;
        return {
            address: addr,
            netmask: prefix >= 0 ? prefixToNetmask(prefix) : "",
            gateway: idx === 0 ? gw : ""
        };
    });
}

function formatIpv4Addresses(rows) {
    const out = [];
    let gateway = "";
    for (let i = 0; i < rows.length; i++) {
        const row = rows[i] || {};
        let addr = String(row.address ?? "").trim();
        const maskRaw = String(row.netmask ?? "").trim();
        const gw = String(row.gateway ?? "").trim();
        if (addr === "" && maskRaw === "" && gw === "")
            continue;

        let prefix = -1;
        const slash = addr.indexOf("/");
        if (slash >= 0) {
            const inlineMask = addr.slice(slash + 1).trim();
            addr = addr.slice(0, slash).trim();
            prefix = maskRaw !== "" ? netmaskToPrefix(maskRaw) : netmaskToPrefix(inlineMask);
        } else {
            prefix = netmaskToPrefix(maskRaw);
        }

        if (!isValidIpv4(addr)) {
            return {
                ok: false,
                addresses: "",
                gateway: "",
                invalidRow: i,
                invalidField: "address",
                error: "Invalid IPv4 address: " + (addr || "(empty)")
            };
        }
        if (prefix < 0) {
            return {
                ok: false,
                addresses: "",
                gateway: "",
                invalidRow: i,
                invalidField: "netmask",
                error: "Invalid IPv4 netmask or prefix: " + (maskRaw || "(empty)")
            };
        }
        if (gw !== "") {
            if (!isValidIpv4(gw)) {
                return {
                    ok: false,
                    addresses: "",
                    gateway: "",
                    invalidRow: i,
                    invalidField: "gateway",
                    error: "Invalid IPv4 gateway: " + gw
                };
            }
            if (gateway === "")
                gateway = gw;
            else if (gateway !== gw) {
                return {
                    ok: false,
                    addresses: "",
                    gateway: "",
                    invalidRow: i,
                    invalidField: "gateway",
                    error: "Only one IPv4 gateway can be configured per profile"
                };
            }
        }
        out.push(addr + "/" + prefix);
    }
    return {
        ok: true,
        addresses: out.join(","),
        gateway: gateway,
        invalidRow: -1,
        invalidField: "",
        error: ""
    };
}

function parseIpv6Addresses(raw, gateway) {
    const s = String(raw ?? "").trim();
    const gw = String(gateway ?? "").trim();
    if (s === "")
        return [];
    const items = s.split(/[,;]/).map(item => item.trim()).filter(Boolean);
    return items.map((entry, idx) => {
        const slash = entry.indexOf("/");
        const addr = slash >= 0 ? entry.slice(0, slash).trim() : entry;
        const prefix = slash >= 0 ? entry.slice(slash + 1).trim() : "64";
        return {
            address: addr,
            prefix: prefix,
            gateway: idx === 0 ? gw : ""
        };
    });
}

function formatIpv6Addresses(rows) {
    const out = [];
    let gateway = "";
    for (let i = 0; i < rows.length; i++) {
        const row = rows[i] || {};
        let addr = String(row.address ?? "").trim();
        let prefixRaw = String(row.prefix ?? "").trim();
        const gw = String(row.gateway ?? "").trim();
        if (addr === "" && prefixRaw === "" && gw === "")
            continue;

        const slash = addr.indexOf("/");
        if (slash >= 0) {
            if (prefixRaw === "")
                prefixRaw = addr.slice(slash + 1).trim();
            addr = addr.slice(0, slash).trim();
        }
        if (!isValidIpv6(addr)) {
            return {
                ok: false,
                addresses: "",
                gateway: "",
                invalidRow: i,
                invalidField: "address",
                error: "Invalid IPv6 address: " + (addr || "(empty)")
            };
        }
        const cleanPrefix = prefixRaw.startsWith("/") ? prefixRaw.slice(1) : prefixRaw;
        if (!/^\d{1,3}$/.test(cleanPrefix) || Number(cleanPrefix) < 0 || Number(cleanPrefix) > 128) {
            return {
                ok: false,
                addresses: "",
                gateway: "",
                invalidRow: i,
                invalidField: "prefix",
                error: "Invalid IPv6 prefix length (0-128): " + (prefixRaw || "(empty)")
            };
        }
        if (gw !== "") {
            if (!isValidIpv6(gw)) {
                return {
                    ok: false,
                    addresses: "",
                    gateway: "",
                    invalidRow: i,
                    invalidField: "gateway",
                    error: "Invalid IPv6 gateway: " + gw
                };
            }
            if (gateway === "")
                gateway = gw;
            else if (gateway !== gw) {
                return {
                    ok: false,
                    addresses: "",
                    gateway: "",
                    invalidRow: i,
                    invalidField: "gateway",
                    error: "Only one IPv6 gateway can be configured per profile"
                };
            }
        }
        out.push(addr + "/" + Number(cleanPrefix));
    }
    return {
        ok: true,
        addresses: out.join(","),
        gateway: gateway,
        invalidRow: -1,
        invalidField: "",
        error: ""
    };
}

function parseRoutes(raw, isV6) {
    const s = String(raw ?? "").trim();
    if (s === "")
        return [];
    const results = [];
    if (s.includes("{")) {
        const blocks = s.match(/\{[^}]*\}/g) || [];
        for (const block of blocks) {
            const inner = block.slice(1, -1);
            const parts = inner.split(",").map(p => p.trim());
            let ipCidr = "";
            let nh = "";
            let mt = "";
            for (const part of parts) {
                const eq = part.indexOf("=");
                if (eq < 0) continue;
                const k = part.slice(0, eq).trim();
                const v = part.slice(eq + 1).trim();
                if (k === "ip" || k === "dst") ipCidr = v;
                else if (k === "nh") nh = v;
                else if (k === "mt") mt = v;
            }
            if (ipCidr === "") continue;
            const slash = ipCidr.indexOf("/");
            const addr = slash >= 0 ? ipCidr.slice(0, slash).trim() : ipCidr;
            const prefix = slash >= 0 ? ipCidr.slice(slash + 1).trim() : (isV6 ? "64" : "24");
            if (isV6) {
                results.push({ address: addr, prefix: prefix, gateway: nh, metric: mt });
            } else {
                const p = netmaskToPrefix(prefix);
                results.push({
                    address: addr,
                    netmask: p >= 0 ? prefixToNetmask(p) : prefix,
                    gateway: nh,
                    metric: mt
                });
            }
        }
        return results;
    }

    const entries = s.split(",").map(e => e.trim()).filter(Boolean);
    for (const entry of entries) {
        const tokens = entry.split(/\s+/).filter(Boolean);
        if (tokens.length === 0) continue;
        const ipCidr = tokens[0];
        const slash = ipCidr.indexOf("/");
        const addr = slash >= 0 ? ipCidr.slice(0, slash).trim() : ipCidr;
        const prefix = slash >= 0 ? ipCidr.slice(slash + 1).trim() : (isV6 ? "64" : "24");
        const gw = tokens.length > 1 ? tokens[1] : "";
        const mt = tokens.length > 2 && /^\d+$/.test(tokens[2]) ? tokens[2] : "";
        if (isV6) {
            results.push({ address: addr, prefix: prefix, gateway: gw, metric: mt });
        } else {
            const p = netmaskToPrefix(prefix);
            results.push({
                address: addr,
                netmask: p >= 0 ? prefixToNetmask(p) : prefix,
                gateway: gw,
                metric: mt
            });
        }
    }
    return results;
}

function formatRoutes(rows, isV6) {
    const out = [];
    for (let i = 0; i < rows.length; i++) {
        const row = rows[i] || {};
        let addr = String(row.address ?? "").trim();
        let maskOrPrefix = String(isV6 ? (row.prefix ?? "") : (row.netmask ?? "")).trim();
        const gw = String(row.gateway ?? "").trim();
        const metric = String(row.metric ?? "").trim();
        if (addr === "" && maskOrPrefix === "" && gw === "" && metric === "")
            continue;

        const slash = addr.indexOf("/");
        if (slash >= 0) {
            if (maskOrPrefix === "")
                maskOrPrefix = addr.slice(slash + 1).trim();
            addr = addr.slice(0, slash).trim();
        }

        if (isV6 ? !isValidIpv6(addr) : !isValidIpv4(addr)) {
            return {
                ok: false,
                routes: "",
                invalidRow: i,
                invalidField: "address",
                error: "Invalid route destination: " + (addr || "(empty)")
            };
        }

        let prefix = -1;
        if (isV6) {
            const clean = maskOrPrefix.startsWith("/") ? maskOrPrefix.slice(1) : maskOrPrefix;
            if (/^\d{1,3}$/.test(clean) && Number(clean) >= 0 && Number(clean) <= 128)
                prefix = Number(clean);
        } else {
            prefix = netmaskToPrefix(maskOrPrefix);
        }
        if (prefix < 0) {
            return {
                ok: false,
                routes: "",
                invalidRow: i,
                invalidField: isV6 ? "prefix" : "netmask",
                error: "Invalid route mask or prefix: " + (maskOrPrefix || "(empty)")
            };
        }

        if (gw !== "" && (isV6 ? !isValidIpv6(gw) : !isValidIpv4(gw))) {
            return {
                ok: false,
                routes: "",
                invalidRow: i,
                invalidField: "gateway",
                error: "Invalid route gateway: " + gw
            };
        }

        if (metric !== "" && !/^\d+$/.test(metric)) {
            return {
                ok: false,
                routes: "",
                invalidRow: i,
                invalidField: "metric",
                error: "Invalid route metric: " + metric
            };
        }

        let token = addr + "/" + prefix;
        if (gw !== "" || metric !== "") {
            const nh = gw !== "" ? gw : (isV6 ? "::" : "0.0.0.0");
            token += " " + nh;
            if (metric !== "")
                token += " " + metric;
        }
        out.push(token);
    }
    return {
        ok: true,
        routes: out.join(","),
        invalidRow: -1,
        invalidField: "",
        error: ""
    };
}

function parseDnsList(raw) {
    const s = String(raw ?? "").trim();
    if (s === "")
        return "";
    return s.split(/[,\s;]+/).map(item => item.trim()).filter(Boolean).join(", ");
}

function formatDnsList(raw, isV6) {
    const s = String(raw ?? "").trim();
    if (s === "")
        return { ok: true, value: "", error: "" };
    const entries = s.split(/[,\s;]+/).map(item => item.trim()).filter(Boolean);
    for (const entry of entries) {
        if (isV6 ? !isValidIpv6(entry) : !isValidIpv4(entry)) {
            return {
                ok: false,
                value: "",
                error: (isV6 ? "Invalid IPv6 DNS server: " : "Invalid IPv4 DNS server: ") + entry
            };
        }
    }
    return { ok: true, value: entries.join(","), error: "" };
}
