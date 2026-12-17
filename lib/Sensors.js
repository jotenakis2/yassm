.pragma library

// Sensor rules shared by the tooltip builder and the settings panel.
//
// One driver label can sit at several sysfs paths: an audio codec that comes
// and goes with the audio stack, an hwmon that renumbers on resume, a thermal
// zone that mirrors a die sensor. The label is what the panel shows, so it is
// the unit of hiding; the path only identifies a row.
//
// The index is built once per hidden list, not once per sensor: a tooltip asks
// the question for every sensor it lists, every second.

function sanitize(value) {
    return String(value === undefined || value === null ? "" : value)
        .replace(/[\u0000-\u001F\u007F-\u009F\uE000-\uE00F\u202A-\u202E\u2066-\u2069]/g, " ")
        .trim();
}

// Index of a `hiddenSensors` setting: exact keys and labels, both looked up by
// property instead of a linear scan with a slice per entry.
function hiddenIndex(hiddenSensors) {
    const keys = Object.create(null);
    const labels = Object.create(null);
    const list = hiddenSensors || [];

    for (let i = 0; i < list.length; i++) {
        const saved = String(list[i]);

        keys[saved] = true;

        const separator = saved.indexOf("|");

        if (separator >= 0) {
            labels[saved.slice(separator + 1)] = true;
        }
    }

    return {
        keys: keys,
        labels: labels
    };
}

function isHidden(index, key, name) {
    if (!index) {
        return false;
    }

    if (index.keys[String(key)] === true) {
        return true;
    }

    const label = name === undefined || name === null ? "" : String(name);

    return label !== "" && index.labels[label] === true;
}

// The name shown for a sensor: the exact path key first, else any saved key
// carrying the same driver label (a custom name follows an hwmon renumber).
// Control characters are neutralised and the name is capped, so a driver label
// cannot drive the tooltip formatting.
function displayName(sensorNames, key, fallback, rawName) {
    const names = sensorNames || ({});
    const exact = String(key);
    let stored = names[exact];
    const label = String(rawName === undefined || rawName === null ? (fallback === undefined || fallback === null ? "" : fallback) : rawName);

    if (stored === undefined || stored === null) {
        for (const saved in names) {
            const separator = String(saved).indexOf("|");

            if (separator >= 0 && String(saved).slice(separator + 1) === label) {
                stored = names[saved];
                break;
            }
        }
    }

    const value = stored === undefined || stored === null ? "" : String(stored).trim();

    return value === "" ? sanitize(fallback).slice(0, 30) : sanitize(value).slice(0, 30);
}

// Whether a saved key still belongs to a detected sensor: used to drop paths
// left behind by a device that disappeared instead of growing the list.
function keyKnown(key, rows) {
    const wanted = String(key);
    const list = rows || [];

    for (let i = 0; i < list.length; i++) {
        if (String(list[i].key) === wanted) {
            return true;
        }
    }

    return false;
}
