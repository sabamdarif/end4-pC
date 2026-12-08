.pragma library

function outputList(raw) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw))
        throw new Error("Invalid output response");
    return Object.keys(raw).map(name => {
        const output = raw[name];
        if (!output || output.name !== name || !Array.isArray(output.modes)
            || !(output.current_mode === null || Number.isInteger(output.current_mode))
            || !(output.logical === null || typeof output.logical === "object"))
            throw new Error("Invalid output information");
        return { name: name, label: [name, output.make, output.model].filter(Boolean).join(" · "),
            enabled: output.current_mode !== null && output.logical !== null };
    });
}

function defaultSource(outputs, focused) {
    return outputs.find(o => /^(eDP|LVDS|DSI)-/i.test(o.name))?.name
        ?? outputs.find(o => o.name === focused)?.name
        ?? outputs.find(o => o.enabled)?.name ?? outputs[0]?.name ?? "";
}

function desiredOutputs(outputs, mode, source, target) {
    if (!["internal", "duplicate", "extend", "external"].includes(mode))
        throw new Error("Invalid projection mode");
    if (!outputs.some(o => o.name === source))
        throw new Error("Source display is not connected");
    if (mode !== "internal" && (!outputs.some(o => o.name === target) || source === target))
        throw new Error("Choose a different connected display");
    return outputs.map(o => ({ name: o.name, enabled: mode === "extend"
        || (mode !== "external" && o.name === source)
        || ((mode === "duplicate" || mode === "external") && o.name === target) }));
}

function outputCommands(current, desired) {
    const connected = desired.filter(o => current.some(c => c.name === o.name));
    if (!connected.some(o => o.enabled))
        throw new Error("At least one connected display must stay enabled");
    // Enable the destination before disabling anything, including during rollback.
    const commands = [];
    for (const enabled of [true, false]) {
        for (const output of connected) {
            if (output.enabled === enabled && current.find(c => c.name === output.name).enabled !== enabled)
                commands.push(["niri", "msg", "output", output.name, enabled ? "on" : "off"]);
        }
    }
    return commands;
}
